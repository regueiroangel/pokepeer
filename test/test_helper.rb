# Helper de tests sin gems. En Linux no existe Win32API ni ws2_32: se sustituye
# por un fake que registra llamadas y permite probar core.rb sin Windows.
$P2P_ROOT = File.expand_path(File.join(File.dirname(__FILE__), ".."))

# ---------------------------------------------------------------------------
# Win32API falso: las funciones se registran por nombre y se resuelven en cada
# llamada, para poder cambiar su comportamiento entre tests.
# ---------------------------------------------------------------------------
class Win32API
  def self.handlers
    @handlers ||= {}
  end

  def self.define(name, &block)
    handlers[name] = block
  end

  def self.clear
    @handlers = {}
  end

  def self.new(dll, name, proto, ret)
    return Slot.new(name)
  end

  class Slot
    def initialize(name)
      @name = name
    end

    # Con P2P_UNSIGNED=1 imita a MiniFFI de mkxp-z 1.3.0, que devuelve los
    # enteros SIN signo (binding/miniffi-binding.cpp: ULONG2NUM(ret)):
    # el -1 de Winsock llega como 4294967295.
    def call(*args)
      handler = Win32API.handlers[@name]
      result = handler ? handler.call(*args) : 0
      if ENV["P2P_UNSIGNED"] == "1" && result.is_a?(Integer) && result < 0
        result += 2 ** 32
      end
      result
    end
  end
end

module FakeWinsock
  class << self
    attr_accessor :last_error, :so_error, :connect_result, :select_results,
                  :select_default, :accept_queue, :binds, :listens, :setsockopts,
                  :sent, :closed, :recv_queues, :pipes, :connect_calls, :select_calls,
                  :next_fd, :bound_port

    def reset!
      @last_error = 0
      @so_error = 0
      @connect_result = 0
      @select_results = []
      @select_default = 1
      @accept_queue = []
      @binds = []
      @listens = []
      @setsockopts = []
      @sent = []
      @closed = []
      @recv_queues = {}
      @pipes = {}
      @connect_calls = 0
      @select_calls = 0
      @next_fd = 100
      @bound_port = 45690
      Win32API.clear
      install
    end

    def fd
      value = @next_fd
      @next_fd += 1
      value
    end

    def binary(str)
      s = str.to_s.dup
      s.force_encoding("ASCII-8BIT") if s.respond_to?(:force_encoding)
      s
    end

    def pipe(first_fd, second_fd)
      @pipes[first_fd] = second_fd
      @pipes[second_fd] = first_fd
    end

    def install
      Win32API.define("socket") { |af, type, proto| FakeWinsock.fd }
      Win32API.define("ioctlsocket") { |fd, cmd, mode| 0 }
      Win32API.define("bind") do |fd, addr, len|
        family, port = addr[0, 4].unpack("Sn")
        FakeWinsock.binds << [fd, family, port]
        FakeWinsock.bound_port = port
        0
      end
      Win32API.define("listen") { |fd, backlog| FakeWinsock.listens << [fd, backlog]; 0 }
      Win32API.define("accept") do |fd, addr, len|
        if FakeWinsock.accept_queue.empty?
          FakeWinsock.last_error = 10035
          -1
        else
          FakeWinsock.accept_queue.shift
        end
      end
      Win32API.define("connect") do |fd, addr, len|
        FakeWinsock.connect_calls += 1
        FakeWinsock.connect_result
      end
      Win32API.define("select") do |nfds, readfds, writefds, exceptfds, timeout|
        FakeWinsock.select_calls += 1
        result = FakeWinsock.select_results.shift
        result.nil? ? FakeWinsock.select_default : result
      end
      Win32API.define("send") do |fd, data, len, flags|
        payload = FakeWinsock.binary(data[0, len])
        FakeWinsock.sent << payload
        peer = FakeWinsock.pipes[fd]
        if peer
          FakeWinsock.recv_queues[peer] ||= []
          FakeWinsock.recv_queues[peer] << payload
        end
        len
      end
      Win32API.define("recv") do |fd, buf, len, flags|
        queue = FakeWinsock.recv_queues[fd] || []
        if queue.empty?
          FakeWinsock.last_error = 10035
          -1
        else
          data = FakeWinsock.binary(queue.shift)
          buf[0, data.size] = data
          data.size
        end
      end
      Win32API.define("setsockopt") do |fd, level, optname, value, len|
        FakeWinsock.setsockopts << [fd, level, optname, value[0, 4].unpack("l")[0]]
        0
      end
      Win32API.define("getsockopt") do |fd, level, optname, buf, len|
        buf[0, 4] = [FakeWinsock.so_error].pack("l")
        0
      end
      Win32API.define("WSAGetLastError") { FakeWinsock.last_error }
      Win32API.define("closesocket") { |fd| FakeWinsock.closed << fd; 0 }
      Win32API.define("getsockname") do |fd, buf, len|
        buf[2, 2] = [FakeWinsock.bound_port].pack("n")
        0
      end
    end
  end
end

FakeWinsock.reset!

# ---------------------------------------------------------------------------
# Carga de las fuentes (sin require_relative: Ruby 1.8.7).
# ---------------------------------------------------------------------------
def p2p_load(relative)
  require File.join($P2P_ROOT, relative)
end

# La suite prueba los sockets falsos de Win32; no cargar core_anil.rb.
ENV["P2P_DISABLE_RUBY_SOCKETS"] = "1"

# Ruta del intérprete que está ejecutando la suite. RbConfig.ruby es 1.9+;
# en Ruby 1.8.7 solo existe Config::CONFIG.
def p2p_ruby_exe
  if defined?(RbConfig) && RbConfig.respond_to?(:ruby)
    return RbConfig.ruby
  end
  if defined?(Config) && Config.const_defined?("CONFIG")
    config = Config::CONFIG
    return File.join(config["bindir"].to_s,
                     config["ruby_install_name"].to_s + config["EXEEXT"].to_s)
  end
  "ruby"
end

["game.rb", "core.rb", "crypto.rb", "link.rb", "core_anil.rb", "protocol.rb", "transport.rb",
 "session.rb", "runtime.rb", "ui.rb", "menu.rb", "npc.rb", "pokemon_codec.rb",
 "trade.rb", "trade_ui.rb", "battle.rb", "random_team.rb", "random_anil.rb", "battle_engine.rb", "battle_anil.rb",
 "battle_hud.rb", "anil.rb"].each do |file|
  path = File.join($P2P_ROOT, "src/p2p", file)
  require path if File.exist?(path)
end

# ---------------------------------------------------------------------------
# Mini framework de tests, sin gems.
# ---------------------------------------------------------------------------
module TinyTest
  def self.cases
    @cases ||= []
  end

  def self.run
    total = 0
    failures = []
    cases.each do |klass|
      names = klass.instance_methods(false).map { |m| m.to_s }.grep(/^test_/).sort
      names.each do |name|
        test = klass.new
        begin
          test.setup
          test.send(name)
          test.teardown
          total += 1
          puts ". #{klass}##{name}"
        rescue Exception => error
          failures << [klass, name, error]
          puts "F #{klass}##{name}: #{error.class}: #{error.message}"
        end
      end
    end
    puts "----------------------------------------"
    puts "#{total} tests, #{failures.length} fallos"
    if failures.empty?
      puts "TODO EN VERDE"
      exit 0
    else
      failures.each do |klass, name, error|
        puts "#{klass}##{name}: #{error.class}: #{error.message}"
        puts((error.backtrace || []).first(6).join("\n"))
      end
      exit 1
    end
  end

  class Case
    def self.inherited(base)
      TinyTest.cases << base
    end

    def setup; end
    def teardown; end

    def assert(condition, message = "assertion fallida")
      raise message unless condition
    end

    def assert_equal(expected, actual, message = nil)
      return if expected == actual
      raise(message || "esperado #{expected.inspect}, obtenido #{actual.inspect}")
    end

    def assert_include(text, fragment, message = nil)
      raise(message || "no se encuentra #{fragment.inspect} en #{text.inspect}") unless text.to_s.include?(fragment)
    end

    def assert_nil(value, message = nil)
      raise(message || "esperado nil, obtenido #{value.inspect}") unless value.nil?
    end
  end
end
