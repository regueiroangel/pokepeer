# Laboratorio de NAT: dos jugadores en redes distintas, cada uno detras de su
# router, con el NAT real de Linux (espacios de red + nftables) y un STUN
# propio. Ejecuta src/p2p/link.rb y session.rb tal cual, en dos procesos.
#
#   jugador A -- router A --+            +-- router B -- jugador B
#   192.168.1.50            |  Internet  |         192.168.1.50
#                           +-- STUN ----+
#
# Los dos usan la misma IP privada a proposito: es lo normal entre casas.
# Necesita root dentro de un contenedor (no toca la red del equipo):
#   podman build -t pokepeer-nat tools/nat_lab
#   podman run --rm --privileged -v "$PWD:/w:ro" --security-opt label=disable \
#     pokepeer-nat ruby /w/tools/nat_lab.rb [escenario...]
require File.expand_path(File.join(File.dirname(__FILE__), "win32_udp"))
require "tmpdir"

STUNS = [["203.0.113.1", 3478], ["203.0.113.2", 3478]]

# --- procesos de dentro de cada red ----------------------------------------

def stun_server
  socks = STUNS.map { |ip, port| s = UDPSocket.new; s.bind(ip, port); s }
  loop do
    IO.select(socks)[0].each do |s|
      data, from = s.recvfrom(1500)
      next if data.bytesize < 20
      xip = from[3].split(".").map { |x| x.to_i }.zip([0x21, 0x12, 0xA4, 0x42]).map { |a, b| a ^ b }
      attr = [0x0020, 8, 0, 1, from[1] ^ 0x2112].pack("nnCCn") + xip.pack("C4")
      s.send([0x0101, attr.bytesize, 0x2112A442].pack("nnN") + data[8, 12] + attr, 0, from[3], from[1])
    end
  end
end

def wait_file(path)
  until File.exist?(path)
    yield
    sleep 0.01
  end
  File.read(path)
end

def put_file(path, text)
  File.write(path + ".tmp", text)
  File.rename(path + ".tmp", path)
end

# espera: segundos que el anfitrion tarda en pegar el codigo de vuelta.
def player(role, dir, espera)
  $stdout.sync = true
  log = proc { |line| puts format("%6.1f %s", Process.clock_gettime(Process::CLOCK_MONOTONIC) % 10_000, line) }
  opts = { :log => log, :stun_servers => STUNS }
  if role == "host"
    link = P2P::Link.new(:host, opts).start
    link.update until link.code
    put_file("#{dir}/sala", link.code)
    text = wait_file("#{dir}/vuelta") { link.update }
    limit = Time.now + espera
    while Time.now < limit
      link.update
      sleep 0.01
    end
    link.accept_peer_code(text) || abort(link.last_error)
  else
    text = wait_file("#{dir}/sala") {}
    link = P2P::Link.new(:guest, opts.merge(:peer_code => P2P::LinkCode.decode(text))).start
    link.update until link.code
    put_file("#{dir}/vuelta", link.code)
  end
  session = nil
  until File.exist?("#{dir}/fin")
    link.update
    if session.nil? && link.connected?
      session = P2P::Session.new(link, { "name" => role }, :role => role.to_sym, :logger => log).start
    end
    session.update if session
    state = session ? session.state : (link.closed? ? :failed : link.state)
    state = :reconnecting if session && link.reconnecting?
    put_file("#{dir}/#{role}.estado", state.to_s) if state != @last
    @last = state
    sleep 0.01
  end
  puts "FIN #{state} #{link.stats.inspect} #{link.last_error}"
end

case ARGV[0]
when "--stun" then stun_server
when "--jugador" then player(ARGV[1], ARGV[2], ARGV[3].to_f); exit
end

# --- montaje de las redes ----------------------------------------------------

class Lab
  attr_reader :dir

  def initialize
    @dir = Dir.mktmpdir("natlab")
    @ns = {}
    @pids = []
  end

  def ns(name)
    pid = spawn("unshare", "-n", "sleep", "600")
    @pids << pid
    @ns[name] = pid
    own = File.readlink("/proc/self/ns/net")
    sleep 0.01 until (File.readlink("/proc/#{pid}/ns/net") rescue own) != own
    sh(name, "ip link set lo up")
  end

  def sh(name, command)
    system("nsenter", "-t", @ns[name].to_s, "-n", "sh", "-ec", command) || raise("fallo en #{name}: #{command}")
  end

  # Cable entre dos redes; los extremos se llaman wan (a) y el nombre dado (b).
  def cable(a, ifa, b, ifb)
    sh(a, "ip link add #{ifa} type veth peer name #{ifb} netns #{@ns[b]}; ip link set #{ifa} up")
    sh(b, "ip link set #{ifb} up")
  end

  # Router domestico: NAT de salida y nada que entre sin pedirlo.
  # simetrico: puerto publico al azar para cada destino.
  def router(name, wan_ip, gateway, lan_net, simetrico = false)
    sh(name, <<-X)
      ip addr add #{wan_ip} dev wan
      ip addr add #{lan_net}.1/24 dev lan
      ip route add default via #{gateway}
      echo 1 > /proc/sys/net/ipv4/ip_forward
      nft -f - <<'N'
      table ip r {
        chain salida { type nat hook postrouting priority 100;
          oifname "wan" masquerade #{'fully-random' if simetrico} ; }
        chain entrada { type filter hook input priority 0;
          iifname "wan" ct state new drop; }
        chain paso { type filter hook forward priority 0;
          iifname "wan" ct state new drop; }
      }
N
    X
  end

  def build(opts)
    %w(inet ra rb a b).each { |n| ns(n) }
    sh("inet", "ip link add name sw0 type bridge; ip link set sw0 up; " +
               "ip addr add 203.0.113.1/24 dev sw0; ip addr add 203.0.113.2/24 dev sw0")
    plug = proc { |r, port| cable(r, "wan", "inet", port); sh("inet", "ip link set #{port} master sw0") }
    plug.call("ra", "pa")
    cable("ra", "lan", "a", "eth")
    router("ra", "203.0.113.10/24", "203.0.113.1", "192.168.1", opts[:sim_a])
    if opts[:cgnat]
      ns("cg")
      plug.call("cg", "pb")
      cable("rb", "wan", "cg", "lan")
      router("cg", "203.0.113.30/24", "203.0.113.1", "100.64.0")
      cable("rb", "lan", "b", "eth")
      router("rb", "100.64.0.20/24", "100.64.0.1", "192.168.1", opts[:sim_b])
    else
      plug.call("rb", "pb")
      cable("rb", "lan", "b", "eth")
      router("rb", "203.0.113.20/24", "203.0.113.1", "192.168.1", opts[:sim_b])
    end
    %w(a b).each { |n| sh(n, "ip addr add 192.168.1.50/24 dev eth; ip route add default via 192.168.1.1") }
    %w(ra rb).each { |n| sh(n, "echo #{opts[:ttl]} > /proc/sys/net/netfilter/nf_conntrack_udp_timeout; " +
                              "echo #{opts[:ttl]} > /proc/sys/net/netfilter/nf_conntrack_udp_timeout_stream") } if opts[:ttl]
    # Retardo y perdida en los dos sentidos de cada linea.
    %w(ra rb).each { |n| sh(n, "tc qdisc add dev wan root netem #{opts[:netem]}; " +
                              "tc qdisc add dev lan root netem #{opts[:netem]}") } if opts[:netem]
    run("inet", "stun", "--stun")
    sleep 0.3
    run("a", "a", "--jugador", "host", @dir, (opts[:espera] || 0).to_s)
    run("b", "b", "--jugador", "guest", @dir, "0")
  end

  def run(name, log, *args)
    @pids << spawn("nsenter", "-t", @ns[name].to_s, "-n", "ruby", File.expand_path(__FILE__), *args,
                   [:out, :err] => "#{@dir}/#{log}.log")
  end

  def states
    %w(host guest).map { |r| (File.read("#{@dir}/#{r}.estado") rescue "") }
  end

  # quien: 0 anfitrion, 1 invitado; sin decirlo, los dos.
  def wait(expected, seconds, quien = nil)
    limit = Time.now + seconds
    until (quien ? [states[quien]] : states).all? { |s| expected.include?(s) }
      raise "se esperaba #{expected.inspect} y hay #{states.inspect}" if Time.now > limit
      sleep 0.05
    end
  end

  def logs
    %w(a b).map { |n| File.read("#{@dir}/#{n}.log") rescue "" }
  end

  def finish
    put_file("#{@dir}/fin", "")
    sleep 0.3
    @pids.reverse_each { |pid| Process.kill("KILL", pid) rescue nil }
    @pids.each { |pid| Process.wait(pid) rescue nil }
  end
end

OK = ["connected"]
CAIDA = ["failed", "disconnected", "closed"]

# Corta la linea de un router durante unos segundos.
def corte(lab, router, seconds)
  lab.sh(router, "nft add table ip corte; nft add chain ip corte c '{ type filter hook forward priority -10; policy drop; }'")
  lab.wait(["reconnecting"], 8)
  sleep [seconds - 4, 0].max
  yield if block_given?
  lab.sh(router, "nft delete table ip corte")
end

SCENARIOS = {
  "casa-casa" => [{}, proc { |l| l.wait(OK, 10); sleep 5; l.wait(OK, 0) }],
  "cgnat" => [{ :cgnat => true }, proc { |l| l.wait(OK, 10) }],
  "linea-mala" => [{ :netem => "delay 40ms 15ms loss 8%" },
                   proc { |l| l.wait(OK, 15); sleep 20; l.wait(OK + ["reconnecting"], 0); l.wait(OK, 6) }],
  "espera-larga" => [{ :ttl => 20, :espera => 45 }, proc { |l| l.wait(OK, 60) }],
  # El anfitrion se rinde a los 30 s; el invitado sigue 180 s por si el codigo
  # de vuelta tarda, asi que solo se mira al anfitrion.
  "un-simetrico" => [{ :sim_b => true }, proc { |l| l.wait(CAIDA, 45, 0) }],
  "dos-simetricos" => [{ :sim_a => true, :sim_b => true }, proc { |l| l.wait(CAIDA, 45, 0) }],
  "corte-10s" => [{}, proc { |l| l.wait(OK, 10); corte(l, "rb", 10); l.wait(OK, 5); sleep 3; l.wait(OK, 0) }],
  "router-reinicia" => [{}, proc { |l|
    l.wait(OK, 10)
    corte(l, "rb", 10) { l.sh("rb", "conntrack -F 2>/dev/null") }
    l.wait(OK, 5)
  }],
  "cambia-ip" => [{}, proc { |l|
    l.wait(OK, 10)
    l.sh("rb", "ip addr del 203.0.113.20/24 dev wan; ip addr add 203.0.113.21/24 dev wan; " +
               "ip route add default via 203.0.113.1; conntrack -F 2>/dev/null")
    l.wait(CAIDA, 40)
  }]
}

names = ARGV.empty? ? SCENARIOS.keys : ARGV
results = names.map do |name|
  Thread.new do
    opts, check = SCENARIOS.fetch(name)
    lab = Lab.new
    t0 = Time.now
    begin
      lab.build(opts)
      check.call(lab)
      error = nil
    rescue StandardError => e
      error = e.message
    end
    lab.finish
    [name, error, Time.now - t0, lab.logs]
  end
end.map { |t| t.value }

results.each do |name, error, seconds, logs|
  puts "#{error ? 'FALLO' : 'ok   '} #{name} (#{seconds.round} s)#{" - #{error}" if error}"
  next unless error || ENV["DETALLE"]
  logs.zip(%w(anfitrion invitado)) { |text, who| puts "  [#{who}]", text.lines.last(25).map { |x| "    " + x } }
end
exit(results.any? { |r| r[1] } ? 1 : 0)
