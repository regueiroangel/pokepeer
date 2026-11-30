# Smoke test del nucleo P2P dentro de mkxp-z.
# Requiere un peer Node en los puertos 45691 (servidor) y 45690 (cliente).
$log = File.open("result.txt", "w")
def log(m); $log.puts(m); $log.flush; end

begin
  load "core.rb"
  log "core cargado"

  # --- CLIENTE: conecta al servidor Node 45691 ---
  begin
    c = P2P::Connection.connect("127.0.0.1", 45691, 5.0)
    log "cliente conectado"
    c.send_message(1, "hola-desde-juego")
    deadline = Time.now + 5
    got = nil
    while Time.now < deadline && !got
      c.poll.each { |m| got = m }
      sleep 0.01
    end
    log "cliente recibe=#{got.inspect}"
    c.close
  rescue Exception => e
    log "CLIENTE FALLO #{e.class}: #{e.message}"
  end

  # --- SERVIDOR: escucha en 45690 y espera al Node ---
  begin
    s = P2P::Server.new(45690, "127.0.0.1")
    log "servidor escuchando puerto=#{s.port}"
    File.open("port_ready.txt", "w") { |f| f.write(s.port.to_s) }
    deadline = Time.now + 8
    conn = nil
    while Time.now < deadline && !conn
      conn = s.poll
      sleep 0.01
    end
    log "servidor conexion=#{conn ? 'si' : 'no'}"
    if conn
      got = nil
      deadline = Time.now + 5
      while Time.now < deadline && !got
        conn.poll.each { |m| got = m }
        sleep 0.01
      end
      log "servidor recibe=#{got.inspect}"
      conn.send_message(2, "hola-desde-juego-servidor")
      conn.close
    end
    s.close
  rescue Exception => e
    log "SERVIDOR FALLO #{e.class}: #{e.message}"
  end

  log "FIN"
rescue Exception => e
  log "GLOBAL FALLO #{e.class}: #{e.message}"
  log (e.backtrace || []).first(8).join(" | ")
ensure
  $log.close
end
exit
