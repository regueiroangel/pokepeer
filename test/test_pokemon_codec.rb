# -*- coding: utf-8 -*-
# Codec de Pokemon (src/p2p/pokemon_codec.rb) con las clases falsas del juego
# de test/fake_game.rb: ida y vuelta sin perder campos, lista blanca, rangos
# y datos que no existen en este juego.
require File.join(File.dirname(__FILE__), "fake_game")

class TestPokemonCodec < TinyTest::Case
  Codec = P2P::PokemonCodec

  def setup
    Codec::GameData.reset
    @notes = []
    Codec.log = proc { |line| @notes << line }
  end

  def teardown
    Codec.log = nil
  end

  def assert_raises_error(fragment)
    begin
      yield
    rescue P2P::Error => error
      assert_include(error.message, fragment)
      return error
    end
    raise "se esperaba P2P::Error con #{fragment.inspect}"
  end

  # Cambia un byte del blob para fabricar entradas malas.
  def tamper(pkmn)
    yield pkmn
    pkmn
  end

  def test_ida_y_vuelta_de_un_pokemon_completo_sin_perder_campos
    original = fake_full_pokemon
    blob = Codec.encode(original)
    copy = Codec.decode(blob)
    assert(copy.is_a?(PokeBattle_Pokemon))
    assert(!copy.equal?(original))
    assert_equal(Codec.snapshot(original), Codec.snapshot(copy))
    # Todos los campos de la lista blanca presentes en el original viajan.
    assert_equal(original.instance_variables.map { |n| n.to_s }.sort -
                 Codec::DERIVED,
                 copy.instance_variables.map { |n| n.to_s }.sort - Codec::DERIVED)
    # Derivados recalculados igual que en el original.
    ["@totalhp", "@attack", "@defense", "@speed", "@spatk", "@spdef"].each do |ivar|
      assert_equal(original.instance_variable_get(ivar), copy.instance_variable_get(ivar), ivar)
    end
    assert_equal(original.hp, copy.hp)
    assert_equal(42, copy.level)
    assert_equal("Chispa", copy.name)
    assert_equal("Ana", copy.ot)
    assert_equal(0xDEADBEEF, copy.trainerID)
    assert_equal(1, copy.form)
    assert_equal(true, copy.shinyflag)
    assert_equal([PBMoves::THUNDERBOLT, 20, 3],
                 [copy.moves[2].id, copy.moves[2].pp, copy.moves[2].ppup])
    assert(copy.moves[2].is_a?(PBMove))
    assert(copy.mail.is_a?(PokemonMail))
    assert_equal("Hola, ¿qué tal?", copy.mail.message)
    assert_equal([25, 0, true, 1, false, false], copy.mail.poke1)
    assert_nil(copy.mail.poke2)
    # Codificar la copia da exactamente los mismos bytes.
    assert_equal(blob, Codec.encode(copy))
  end

  def test_check_devuelve_el_blob_y_cabe_en_un_trozo
    blob = Codec.check(fake_full_pokemon)
    assert(blob.size < P2P::Session::BULK_CHUNK, "ocupa #{blob.size} B")
    assert_equal("PZK", blob[0, 3])
  end

  def test_pokemon_recien_creado_y_campos_ausentes_siguen_ausentes
    pkmn = PokeBattle_Pokemon.new(PBSpecies::BULBASAUR, 5)
    copy = Codec.decode(Codec.check(pkmn))
    assert_equal(5, copy.level)
    assert(!copy.instance_variables.map { |n| n.to_s }.include?("@form"))
    assert(!copy.instance_variables.map { |n| n.to_s }.include?("@shadow"))
  end

  def test_textos_utf8_conservan_la_codificacion
    pkmn = PokeBattle_Pokemon.new(PBSpecies::PIKACHU, 10, "Íñigo")
    pkmn.name = "Pikachú"
    copy = Codec.decode(Codec.encode(pkmn))
    assert_equal("Pikachú", copy.name)
    assert_equal("Íñigo", copy.ot)
    if copy.name.respond_to?(:encoding)
      assert_equal("UTF-8", copy.name.encoding.to_s)
      # Juntar con un texto del juego no lanza CompatibilityError.
      assert_include("¡Cuida bien de " + copy.name + "!", "Pikachú")
    end
  end

  # attr_accessor :id del reto aleatorio (248 - RandomMain.rb:965).
  def test_id_del_reto_aleatorio_viaja
    pkmn = PokeBattle_Pokemon.new(PBSpecies::PIKACHU, 10)
    pkmn.instance_variable_set("@id", 25)
    copy = Codec.decode(Codec.check(pkmn))
    assert_equal(25, copy.instance_variable_get("@id"))
  end

  def test_fusion_viaja_anidada
    kyurem = PokeBattle_Pokemon.new(PBSpecies::KYUREM, 70)
    kyurem.fused = PokeBattle_Pokemon.new(PBSpecies::RESHIRAM, 70, "Luis", 99)
    copy = Codec.decode(Codec.check(kyurem))
    assert(copy.fused.is_a?(PokeBattle_Pokemon))
    assert_equal(PBSpecies::RESHIRAM, copy.fused.species)
    assert_equal("Luis", copy.fused.ot)
  end

  def test_fusion_dentro_de_fusion_se_rechaza
    a = PokeBattle_Pokemon.new(PBSpecies::KYUREM, 70)
    b = PokeBattle_Pokemon.new(PBSpecies::RESHIRAM, 70)
    b.fused = PokeBattle_Pokemon.new(PBSpecies::PIKACHU, 70)
    a.fused = b
    assert_raises_error("fusion") { Codec.encode(a) }
  end

  def test_campo_desconocido_no_se_manda
    pkmn = PokeBattle_Pokemon.new(PBSpecies::PIKACHU, 10)
    pkmn.instance_variable_set("@trucado", 1)
    assert_raises_error("@trucado no soportado") { Codec.encode(pkmn) }
  end

  def test_chatter_se_omite_y_se_avisa
    pkmn = PokeBattle_Pokemon.new(PBSpecies::PIKACHU, 10)
    pkmn.chatter = Object.new
    copy = Codec.decode(Codec.check(pkmn))
    assert_nil(copy.chatter)
    assert(@notes.any? { |line| line.include?("@chatter") })
  end

  def test_tipo_o_rango_no_valido_al_codificar
    assert_raises_error("@iv") { Codec.encode(tamper(fake_full_pokemon) { |p| p.iv = [32, 0, 0, 0, 0, 0] }) }
    assert_raises_error("@iv") { Codec.encode(tamper(fake_full_pokemon) { |p| p.iv = [1, 2, 3] }) }
    assert_raises_error("@name") { Codec.encode(tamper(fake_full_pokemon) { |p| p.name = :simbolo }) }
    assert_raises_error("@shinyflag") { Codec.encode(tamper(fake_full_pokemon) { |p| p.shinyflag = 1 }) }
    assert_raises_error("@species") { Codec.encode(tamper(fake_full_pokemon) { |p| p.species = nil }) }
    assert_raises_error("@moves") { Codec.encode(tamper(fake_full_pokemon) { |p| p.moves << PBMove.new(1) }) }
    assert_raises_error("@moves") { Codec.encode(tamper(fake_full_pokemon) { |p| p.moves[0].ppup = 4 }) }
  end

  def test_especie_movimiento_y_objeto_que_no_existen_se_rechazan
    pkmn = fake_full_pokemon
    pkmn.species = 700 # por debajo de maxValue pero sin constante
    assert_raises_error("especie 700 no existe") { Codec.decode(Codec.encode(pkmn)) }
    pkmn = fake_full_pokemon
    pkmn.species = 9000
    assert_raises_error("especie 9000 no existe") { Codec.decode(Codec.encode(pkmn)) }
    pkmn = fake_full_pokemon
    pkmn.moves[1] = PBMove.new(600)
    assert_raises_error("movimiento 600 no existe") { Codec.decode(Codec.encode(pkmn)) }
    pkmn = fake_full_pokemon
    pkmn.item = 555
    assert_raises_error("objeto 555 no existe") { Codec.decode(Codec.encode(pkmn)) }
    pkmn = fake_full_pokemon
    pkmn.mail.item = 556
    assert_raises_error("carta 556 no existe") { Codec.decode(Codec.encode(pkmn)) }
  end

  def test_nivel_ps_evs_y_pp_imposibles_se_rechazan
    pkmn = fake_full_pokemon
    pkmn.exp = 0 # nivel 0
    assert_raises_error("nivel 0") { Codec.decode(Codec.encode(pkmn)) }
    pkmn = fake_full_pokemon
    pkmn.ev = [255, 255, 1, 0, 0, 0]
    assert_raises_error("EVs: 511") { Codec.decode(Codec.encode(pkmn)) }
    pkmn = fake_full_pokemon
    pkmn.hp = 9000
    assert_raises_error("PS 9000") { Codec.decode(Codec.encode(pkmn)) }
    pkmn = fake_full_pokemon
    pkmn.moves[0].pp = 99
    assert_raises_error("PP 99") { Codec.decode(Codec.encode(pkmn)) }
    pkmn = fake_full_pokemon
    pkmn.name = "Mal\nnombre"
    assert_raises_error("caracteres de control") { Codec.decode(Codec.encode(pkmn)) }
  end

  def test_blobs_mal_formados_lanzan_p2p_error
    blob = Codec.encode(fake_full_pokemon)
    assert_raises_error("no es un Pokemon") { Codec.decode("XXX" + blob[3..-1]) }
    assert_raises_error("version") { Codec.decode("PZK" + [99].pack("C") + blob[4..-1]) }
    assert_raises_error("incompleto") { Codec.decode(blob[0, blob.size - 5]) }
    assert_raises_error("sobrantes") { Codec.decode(blob + "x") }
    assert_raises_error("maximo") { Codec.decode("PZK" + ("x" * Codec::MAX_BLOB)) }
    # Campo fuera de la lista blanca: id 200.
    bad = "PZK" + [Codec::VERSION, 1, 200, Codec::T_NIL].pack("CCCC")
    assert_raises_error("campo 200 fuera de la lista blanca") { Codec.decode(bad) }
    # Campo repetido.
    w = Codec::Writer.new
    w.raw("PZK"); w.u8(Codec::VERSION); w.u8(2)
    w.u8(1); w.int(25); w.u8(1); w.int(25)
    assert_raises_error("repetido") { Codec.decode(w.data) }
    # Falta un obligatorio.
    w = Codec::Writer.new
    w.raw("PZK"); w.u8(Codec::VERSION); w.u8(1); w.u8(1); w.int(25)
    assert_raises_error("obligatorio") { Codec.decode(w.data) }
    # Entero con basura.
    w = Codec::Writer.new
    w.raw("PZK"); w.u8(Codec::VERSION); w.u8(1); w.u8(1)
    w.u8(Codec::T_INT); w.u8(3); w.raw("1e3")
    assert_raises_error("entero no valido") { Codec.decode(w.data) }
  end

  # Ningun byte cambiado al azar debe dar otra cosa que un Pokemon valido o
  # un P2P::Error (nada de NoMethodError, TypeError...).
  def test_bytes_al_azar_solo_dan_p2p_error
    blob = Codec.encode(fake_full_pokemon)
    srand(1234)
    300.times do
      bad = blob.dup
      pos = rand(bad.size)
      bad[pos, 1] = [rand(256)].pack("C")
      begin
        Codec.decode(bad)
      rescue P2P::Error
      end
    end
    200.times do
      cut = blob[0, rand(blob.size)]
      begin
        Codec.decode(cut)
      rescue P2P::Error
      end
    end
  end

  def test_identidad_estable_al_evolucionar_y_cambiar_mote
    pkmn = fake_full_pokemon
    before = Codec.identity(pkmn)
    pkmn.species = PBSpecies::RAICHU
    pkmn.name = "Otro"
    assert_equal(before, Codec.identity(pkmn))
    other = fake_full_pokemon
    other.personalID += 1
    assert(Codec.identity(other) != before)
  end

  # En el Ruby del juego "2 ** 40" valia 0: el codec no usa potencias y
  # acepta las fechas reales (timeReceived de una partida: 1.7e9-1.8e9).
  def test_sin_potencias_y_fechas_reales
    source = File.read(File.join($P2P_ROOT, "src/p2p/pokemon_codec.rb"))
    codigo = source.split("\n").reject { |l| l.strip =~ /\A#/ }.join("\n")
    assert_equal(nil, codigo[/\*\*/], "no usar ** en el codec")
    pkmn = PokeBattle_Pokemon.new(PBSpecies::PIKACHU, 10)
    pkmn.timeReceived = 1_781_816_318
    pkmn.timeEggHatched = 1_718_631_887
    pkmn.formTime = 0xFFFFFFFF
    copy = Codec.decode(Codec.check(pkmn))
    assert_equal(1_781_816_318, copy.timeReceived)
    assert_equal(0xFFFFFFFF, copy.formTime)
  end

  def test_sin_marshal_ni_hilos
    source = File.read(File.join($P2P_ROOT, "src/p2p/pokemon_codec.rb"))
    assert_equal(nil, source[/Thread|Marshal\.(load|dump)|require_relative|JSON\.|\beval\b/])
  end
end
