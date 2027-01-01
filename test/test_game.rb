# Perfil de juego: el mismo codigo debe comportarse distinto en Pokemon Z
# (Essentials v16) y en Pokemon Anil (Essentials v21), sin tocar la red.
class TestGame < TinyTest::Case
  def setup
    [:Essentials, :GameData, :Settings].each do |name|
      Object.send(:remove_const, name) if Object.const_defined?(name, false)
    end
  end

  def teardown
    [:Essentials, :GameData, :Settings].each do |name|
      Object.send(:remove_const, name) if Object.const_defined?(name, false)
    end
  end

  def test_pokemon_z_es_el_perfil_por_defecto
    assert_equal(false, P2P::Game.modern?)
    assert_equal("2.18", P2P::Game.version)
    assert_equal("Pokemon Z", P2P::Game.name)
    assert(P2P::Game.receptionist?)
    assert_equal(false, P2P::Game.menu_key_always?)
  end

  def test_detecta_pokemon_anil_y_lee_su_version_de_settings
    module_split = <<-RUBY
      module Essentials; VERSION = "21.1"; end
      module GameData; end
      module Settings; GAME_VERSION = "4.1.1"; end
    RUBY
    eval(module_split, TOPLEVEL_BINDING)
    assert_equal(true, P2P::Game.modern?)
    assert_equal("4.1.1", P2P::Game.version)
    assert_equal("Pokemon Anil", P2P::Game.name)
    assert_equal(false, P2P::Game.receptionist?)
    assert(P2P::Game.menu_key_always?)
  end

  def test_anil_sin_settings_usa_la_version_conocida
    eval('module Essentials; VERSION = "21.1"; end', TOPLEVEL_BINDING)
    assert_equal(true, P2P::Game.modern?)
    assert_equal(P2P::Game::MODERN_VERSION, P2P::Game.version)
  end

  def test_familia_acepta_sufijos_y_tildes
    assert_equal("pokemon opalo", P2P::Game.family("Pokemon Opalo"))
    assert_equal("pokemon opalo", P2P::Game.family("Pok\xC3\xA9mon \xC3\x93palo Guest"))
    assert_equal("reminiscencia", P2P::Game.family("Reminiscencia V2.3"))
    assert_equal("pokemon z", P2P::Game.family("Pokemon Z CombateA"))
    assert_equal("pokemon unbreakable ties", P2P::Game.family("Pok\xC3\xA9mon Unbreakable Ties"))
    assert_equal("pokemon u", P2P::Game.fold("POK\xC3\x89MON \xC3\x9C"))
    assert_equal("pokono", P2P::Game.fold("POKO\xC3\x91O"))
  end

  def test_copia_con_titulo_desconocido_conserva_version_base_y_comportamiento_z
    viejo = P2P::Game.instance_variable_get(:@ini_title)
    begin
      P2P::Game.instance_variable_set(:@ini_title, "PP_A")
      assert_equal("2.18", P2P::Game.version)
      assert(P2P::Game.legacy_z?)
      assert(P2P::Game.receptionist?)
    ensure
      P2P::Game.instance_variable_set(:@ini_title, viejo)
    end
  end

  def test_v19_player_metadata_por_tipo
    eval <<-RUBY, TOPLEVEL_BINDING
      module Settings; end
      module GameData
        class Metadata
          def self.get_player(i)
            [[:PLAYER_A, "chico"], [:PLAYER_B, "chica"]][i]
          end
        end
      end
    RUBY
    id = P2P::Game.trainer_type_id(Struct.new(:trainer_type).new(:PLAYER_B))
    data = P2P::Game.player_metadata_for(id)
    assert_equal(:PLAYER_B, data.trainer_type)
    assert_equal("chica", data.walk_charset)
    assert_equal(nil, P2P::Game.player_metadata_for(0))
  ensure
    GameData.send(:remove_const, :Metadata) if defined?(GameData) && GameData.const_defined?(:Metadata)
  end

  def test_trainer_de_z_con_trainertype_entero
    viejo = $Trainer if defined?($Trainer)
    begin
      $Trainer = Struct.new(:name, :id, :trainertype).new("Ana", 1234, 7)
      assert_equal("Ana", P2P::Game.trainer.name)
      assert_equal(7, P2P::Game.trainer_type_id(P2P::Game.trainer))
    ensure
      $Trainer = viejo
    end
  end

  def test_trainer_de_anil_con_player_y_tipo_simbolo
    eval('module Essentials; VERSION = "21.1"; end', TOPLEVEL_BINDING)
    nuevo = $player if defined?($player)
    viejo = $Trainer if defined?($Trainer)
    begin
      $Trainer = nil
      $player = Struct.new(:name, :id, :trainer_type).new("Luis", 555, :PLAYER)
      assert_equal("Luis", P2P::Game.trainer.name)
      id = P2P::Game.trainer_type_id(P2P::Game.trainer)
      assert(id.is_a?(Integer) && id >= 0 && id <= 0xFFFF)
      assert_equal(id, P2P::Game.trainer_type_id($player), "debe ser determinista")
    ensure
      $player = nuevo
      $Trainer = viejo
    end
  end

  # El rival salia con el dibujo del jugador local y en el menu, como silueta.
  def test_reconoce_al_protagonista_del_otro_jugador
    eval('module Essentials; VERSION = "21.1"; end', TOPLEVEL_BINDING)
    eval <<-RUBY, TOPLEVEL_BINDING
      module GameData
        class PlayerMetadata
          Datos = Struct.new(:trainer_type, :walk_charset)
          def self.each
            yield Datos.new(:PLAYER_A, "chico")
            yield Datos.new(:PLAYER_B, "chica")
          end
        end
      end
    RUBY
    id = P2P::Game.trainer_type_id(Struct.new(:trainer_type).new(:PLAYER_B))
    assert_equal("chica", P2P::Game.player_metadata_for(id).walk_charset)
    assert_equal(nil, P2P::Game.player_metadata_for(0))
  ensure
    GameData.send(:remove_const, :PlayerMetadata)
  end

  def test_la_identidad_del_runtime_lleva_la_version_y_el_entrenador_de_anil
    eval('module Settings; GAME_VERSION = "4.1.1"; end', TOPLEVEL_BINDING)
    eval('module GameData; end', TOPLEVEL_BINDING)
    nuevo = $player if defined?($player)
    saved = P2P::Runtime.instance
    begin
      $player = Struct.new(:name, :id, :trainer_type).new("Luis", 555, :PLAYER)
      P2P::Runtime.instance_variable_set(:@instance, nil)
      identidad = P2P::Runtime.instance.identity
      assert_equal("4.1.1", identidad["game"])
      assert_equal("Luis", identidad["name"])
      assert_equal(555, identidad["trainer_id"])
      assert(identidad["trainertype"].is_a?(Integer))
      assert(identidad["hash"].to_s.length > 0)
    ensure
      $player = nuevo
      P2P::Runtime.instance_variable_set(:@instance, saved)
    end
  end
end
