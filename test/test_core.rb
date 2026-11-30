# Tests de core.rb con un ws2_32 falso (no hay Win32API en Linux).
class TestCore < TinyTest::Case
  def setup
    FakeWinsock.reset!
  end

  def test_servidor_activa_reuseaddr_antes_de_bind
    server = P2P::Server.new(45690, "0.0.0.0")
    assert_equal(1, FakeWinsock.setsockopts.length)
    fd, level, optname, value = FakeWinsock.setsockopts[0]
    assert_equal(P2P::Win32::SOL_SOCKET, level)
    assert_equal(P2P::Win32::SO_REUSEADDR, optname)
    assert_equal(1, value)
    assert_equal(45690, FakeWinsock.binds[0][2])
    assert_equal(1, FakeWinsock.listens.length)
    assert_equal(45690, server.port)
    server.close
  end

  def test_connect_usa_select_y_pump_sin_sleep
    FakeWinsock.connect_result = -1
    FakeWinsock.last_error = P2P::Win32::WSAEWOULDBLOCK
    FakeWinsock.select_results = [0, 0, 1]
    pumps = 0
    sock = P2P::Socket.tcp
    # Si connect llamara a sleep, esto fallaria.
    class << sock
      def sleep(seconds)
        raise "connect no debe usar sleep bloqueante"
      end
    end
    assert_equal(true, sock.connect("127.0.0.1", 45691, 2.0, proc { pumps += 1 }))
    assert_equal(2, pumps)
    assert_equal(3, FakeWinsock.select_calls)
    assert_equal(1, FakeWinsock.connect_calls)
    sock.close
  end

  def test_connect_con_timeout_y_pump
    FakeWinsock.connect_result = -1
    FakeWinsock.last_error = P2P::Win32::WSAEINPROGRESS
    FakeWinsock.select_default = 0
    pumps = 0
    begin
      P2P::Connection.connect("127.0.0.1", 45691, 0.05, nil, proc { pumps += 1 })
      raise "deberia dar timeout"
    rescue P2P::ConnectionError => e
      assert_include(e.message, "timeout")
    end
    assert(pumps >= 2)
  end

  def test_poll_devuelve_tipo_entero_y_payload
    sock = P2P::Socket.tcp
    conn = P2P::Connection.new(sock)
    frame = P2P::Protocol.encode(P2P::Protocol::PING, "abc")
    FakeWinsock.recv_queues[sock.fd] = [frame]
    messages = conn.poll
    assert_equal(1, messages.length)
    assert_equal(P2P::Protocol::PING, messages[0][0])
    assert_equal("abc", messages[0][1])
  end

  def test_frames_parciales_se_acumulan
    sock = P2P::Socket.tcp
    conn = P2P::Connection.new(sock)
    frame = P2P::Protocol.encode(P2P::Protocol::PONG, "xyz")
    FakeWinsock.recv_queues[sock.fd] = [frame[0, 3], frame[3, frame.size]]
    assert_equal(0, conn.poll_frames.length)
    assert_equal(3, conn.instance_variable_get(:@inbuf).size)
    assert_equal([frame], conn.poll_frames)
  end

  def test_buffer_de_entrada_tiene_tope
    sock = P2P::Socket.tcp
    conn = P2P::Connection.new(sock)
    grande = P2P::Protocol.encode(P2P::Protocol::PING,
      "x" * (P2P::Connection::MAX_INPUT_BUFFER + 16))
    FakeWinsock.recv_queues[sock.fd] = [grande]
    assert_equal(0, conn.poll_frames.length)
    assert_equal(true, conn.closed?)
    assert_equal("", conn.instance_variable_get(:@inbuf))
  end

  def test_frame_invalido_cierra_conexion
    sock = P2P::Socket.tcp
    conn = P2P::Connection.new(sock)
    FakeWinsock.recv_queues[sock.fd] = [[0].pack("N") + "\x01"]
    assert_equal(0, conn.poll_frames.length)
    assert_equal(true, conn.closed?)
  end

  def test_send_frame_envia_bytes_por_el_socket
    sock = P2P::Socket.tcp
    conn = P2P::Connection.new(sock)
    frame = P2P::Protocol.encode_message(P2P::Protocol::PING, "seq" => 1, "time" => 2)
    assert_equal(true, conn.send_frame(frame))
    assert_equal(1, FakeWinsock.sent.length)
    assert_equal(frame, FakeWinsock.sent[0])
  end
end
