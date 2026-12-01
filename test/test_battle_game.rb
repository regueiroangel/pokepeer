# Integracion del lanzador del combate (BattleGame, menu y mapa) con clases
# falsas del juego. Va en un SUBPROCESO (test/battle_game_probe.rb), como
# test_preload.rb, para no dejar PokeBattle_Battle ni Graphics falsos en el
# proceso de la suite.
class TestBattleGame < TinyTest::Case
  def test_reto_en_el_mapa_combate_completo_y_partida_intacta
    probe = File.join($P2P_ROOT, "test", "battle_game_probe.rb")
    interprete = ENV["P2P_PROBE_RUBY"].to_s
    interprete = p2p_ruby_exe if interprete.empty?
    salida = `#{interprete.inspect} #{probe.inspect} 2>&1`
    assert($?.exitstatus == 0 && salida.include?("PROBE OK"),
           "el subproceso fallo:\n#{salida.split("\n").last(15).join("\n")}")
  end
end
