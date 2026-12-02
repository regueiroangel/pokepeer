# PokePeer Online - transporte (Ruby 1.8.7 compatible)
# Interfaz minima usada por Session: send_frame(frame), poll() -> [frames],
# closed? y close(). No hay hilos: todo se bombea desde el update del juego.
module P2P
  module Transport
    # Adaptador sobre P2P::Connection (core.rb). La conexion ya hace framing,
    # aqui solo se exponen frames ya codificados.
    class ConnectionAdapter
      def initialize(connection)
        @connection = connection
      end

      def connection
        @connection
      end

      def send_frame(frame)
        return @connection.send_frame(frame)
      end

      def poll
        return @connection.poll_frames
      end

      def closed?
        return @connection.closed?
      end

      def close
        return @connection.close
      end
    end

    # Transporte en memoria para tests y para la prueba de dos instancias sin
    # sockets. Se conecta a otro FakeTransport mediante el atributo peer.
    class FakeTransport
      attr_accessor :peer
      attr_reader :sent

      def initialize
        @sent = []
        @inbox = []
        @closed = false
        @peer = nil
      end

      def send_frame(frame)
        raise ClosedError, "transporte cerrado" if @closed
        data = binary(frame)
        @sent << data.dup
        @peer.receive_frame(data) if @peer
        return true
      end

      # Entrega un frame a este transporte (lo recibira en el proximo poll).
      def receive_frame(frame)
        @inbox << binary(frame).dup unless @closed
        return true
      end

      def poll
        frames = @inbox
        @inbox = []
        return frames
      end

      # Inyeccion directa para tests (no forma parte de la interfaz).
      alias test_receive receive_frame

      def closed?
        return @closed
      end

      def close
        @closed = true
        return true
      end

      def pending
        return @inbox.length
      end

      def binary(frame)
        return P2P::Protocol.binary(frame) if P2P::Protocol.respond_to?(:binary)
        frame.to_s.dup
      end

      private :binary
    end
  end
end
