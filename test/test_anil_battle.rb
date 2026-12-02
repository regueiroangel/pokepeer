# Instalacion del motor de combate v21 en un subproceso, sin dejar los
# alias PokeBattle_* ni parches de Battle en la suite principal.
class TestAnilBattleInstall < TinyTest::Case
  def test_instala_sobre_battle_v21
    probe = File.join($P2P_ROOT, "test", "anil_battle_probe.rb")
    interprete = ENV["P2P_PROBE_RUBY"].to_s
    interprete = p2p_ruby_exe if interprete.empty?
    salida = `#{interprete.inspect} #{probe.inspect} 2>&1`
    assert($?.exitstatus == 0 && salida.include?("PROBE OK"),
           "el subproceso fallo:\n#{salida.split("\n").last(15).join("\n")}")
  end
end
