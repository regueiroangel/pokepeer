# Tests del registro y del codec binario (sin Marshal).
class TestProtocol < TinyTest::Case
  def test_version_y_nombres
    assert_equal(2, P2P::Protocol::VERSION)
    assert_equal("0.5.0-beta.11", P2P::MOD_VERSION)
    assert_equal("2.18", P2P::Protocol::GAME_VERSION)
    assert_equal("HELLO", P2P::Protocol.name_for(P2P::Protocol::HELLO))
    assert_equal("PONG", P2P::Protocol.name_for(P2P::Protocol::PONG))
  end

  def test_tipos_reservados_solo_constantes
    assert_equal(20, P2P::Protocol::TRADE_OFFER)
    assert_equal(30, P2P::Protocol::BATTLE_CHALLENGE)
    assert_equal(false, P2P::Protocol.implemented?(P2P::Protocol::TRADE_OFFER))
    # El combate registra los suyos (battle.rb, Protocol.register).
    assert_equal(true, P2P::Protocol.implemented?(P2P::Protocol::BATTLE_END))
    assert_equal(true, P2P::Protocol.implemented?(P2P::Protocol::HELLO))
  end

  def test_roundtrip_hello
    identidad = P2P::Protocol.normalize_identity(
      :name => "Ash", :trainer_id => 12345, :trainertype => 4, :gender => 1
    )
    frame = P2P::Protocol.encode_message(P2P::Protocol::HELLO, identidad)
    type, values = P2P::Protocol.decode_frame(frame)
    assert_equal(P2P::Protocol::HELLO, type)
    assert_equal(2, values["protocol"])
    assert_equal(P2P::MOD_VERSION, values["mod"])
    assert_equal("2.18", values["game"])
    assert_equal("Ash", values["name"])
    assert_equal(12345, values["trainer_id"])
    assert_equal(4, values["trainertype"])
    assert_equal(1, values["gender"])
  end

  def test_nombre_no_ascii_no_rompe_el_codec
    frame = P2P::Protocol.encode_message(P2P::Protocol::HELLO,
      "name" => "JosÃ©", "trainer_id" => 7)
    type, values = P2P::Protocol.decode_frame(frame)
    assert_equal(P2P::Protocol::HELLO, type)
    # En Ruby 1.8 los strings son bytes: se compara la secuencia UTF-8.
    assert_equal(P2P::Protocol.binary("JosÃ©"), values["name"])
  end

  def test_ping_pong_y_reject
    ping = P2P::Protocol.encode_message(P2P::Protocol::PING, "seq" => 3, "time" => 1234)
    type, values = P2P::Protocol.decode_frame(ping)
    assert_equal(P2P::Protocol::PING, type)
    assert_equal(3, values["seq"])
    assert_equal(1234, values["time"])

    reject = P2P::Protocol.encode_message(P2P::Protocol::REJECT,
      "reason" => "version de protocolo distinta", "protocol" => 2, "game" => "2.18")
    type, values = P2P::Protocol.decode_frame(reject)
    assert_equal(P2P::Protocol::REJECT, type)
    assert_equal("version de protocolo distinta", values["reason"])
    assert_equal(2, values["protocol"])
  end

  # HELLO del protocolo 1 (sin "mod"): se decodifica con mod vacio; un
  # campo que no sea el opcional del final sigue siendo error.
  def test_hello_sin_mod_del_protocolo_1
    completo = P2P::Protocol.encode_message(P2P::Protocol::HELLO,
      P2P::Protocol.normalize_identity("name" => "Ash", "mod" => ""))
    sin_mod = completo[0, completo.size - 2]
    sin_mod[0, 4] = [sin_mod.size - 4].pack("N")
    type, values = P2P::Protocol.decode_frame(sin_mod)
    assert_equal(P2P::Protocol::HELLO, type)
    assert_equal("", values["mod"])
    assert_equal("Ash", values["name"])
    corto = sin_mod[0, sin_mod.size - 3]
    corto[0, 4] = [corto.size - 4].pack("N")
    begin
      P2P::Protocol.decode_frame(corto)
      raise "deberia fallar"
    rescue P2P::Error => error
      assert_include(error.message, "payload corto")
    end
  end

  # Lo no registrado se rechaza antes de mirar el payload. TRADE_OFFER ya
  # esta registrado (trade.rb) pero como blob: suelto no se decodifica.
  def test_lista_blanca_rechaza_trade
    [[77, "lista blanca"], [50, "lista blanca"],
     [P2P::Protocol::TRADE_OFFER, "sin esquema"]].each do |type, fragment|
      frame = P2P::Protocol.encode(type, "cualquier cosa")
      begin
        P2P::Protocol.decode_frame(frame)
        raise "deberia rechazar #{type}"
      rescue P2P::Error => e
        assert_include(e.message, fragment)
      end
    end
  end

  def test_frame_malformado
    begin
      P2P::Protocol.decode_frame([3].pack("N"))
      raise "deberia rechazar frame corto"
    rescue P2P::Error
      assert(true)
    end
    begin
      P2P::Protocol.decode_frame([P2P::Protocol::MAX_FRAME + 2].pack("N") + "\x01")
      raise "deberia rechazar frame gigante"
    rescue P2P::Error
      assert(true)
    end
  end

  def test_generacion_de_frames_y_resto
    a = P2P::Protocol.encode(P2P::Protocol::PING, "abc")
    b = P2P::Protocol.encode(P2P::Protocol::PONG, "de")
    frames, rest = P2P::Protocol.split_frames(a + b + "xy")
    assert_equal(2, frames.length)
    assert_equal("xy", rest)
  end

  def test_sin_marshal_ni_json_en_el_protocolo
    source = File.read(File.join($P2P_ROOT, "src/p2p/protocol.rb"))
    assert_equal(nil, source[/Marshal\.(load|dump)|JSON\.|require_relative/])
  end
end
