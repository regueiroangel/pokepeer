# Tests de la interfaz de transporte y del adaptador sobre Connection.
class TestTransport < TinyTest::Case
  class StubConnection
    attr_reader :frames_sent

    def initialize
      @frames_sent = []
      @frames_in = []
      @closed = false
    end

    def send_frame(frame)
      @frames_sent << frame
      true
    end

    def poll_frames
      frames = @frames_in
      @frames_in = []
      frames
    end

    def receive(frame)
      @frames_in << frame
    end

    def closed?
      @closed
    end

    def close
      @closed = true
    end
  end

  def test_fake_transport_entrega_frames_al_peer
    a = P2P::Transport::FakeTransport.new
    b = P2P::Transport::FakeTransport.new
    a.peer = b
    b.peer = a
    frame = P2P::Protocol.encode_message(P2P::Protocol::HELLO, "name" => "Ash")
    assert_equal(true, a.send_frame(frame))
    assert_equal(1, a.sent.length)
    assert_equal(1, b.pending)
    assert_equal([frame], b.poll)
    assert_equal(0, b.pending)
  end

  def test_fake_transport_closed
    t = P2P::Transport::FakeTransport.new
    assert_equal(false, t.closed?)
    t.close
    assert_equal(true, t.closed?)
    begin
      t.send_frame("x")
      raise "deberia fallar"
    rescue P2P::ClosedError
      assert(true)
    end
  end

  def test_adaptador_usa_connection
    conn = StubConnection.new
    adapter = P2P::Transport::ConnectionAdapter.new(conn)
    frame = P2P::Protocol.encode_message(P2P::Protocol::PING, "seq" => 1, "time" => 2)
    adapter.send_frame(frame)
    assert_equal([frame], conn.frames_sent)
    conn.receive(frame)
    assert_equal([frame], adapter.poll)
    assert_equal(false, adapter.closed?)
    adapter.close
    assert_equal(true, conn.closed?)
  end

  def test_adaptador_sobre_connection_real
    FakeWinsock.reset!
    sock = P2P::Socket.tcp
    conn = P2P::Connection.new(sock)
    adapter = P2P::Transport::ConnectionAdapter.new(conn)
    frame = P2P::Protocol.encode_message(P2P::Protocol::PONG, "seq" => 5, "time" => 9)
    adapter.send_frame(frame)
    assert_equal(frame, FakeWinsock.sent[0])
    FakeWinsock.recv_queues[sock.fd] = [frame]
    assert_equal([frame], adapter.poll)
  end
end
