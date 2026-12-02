# Adaptadores de intercambio de Anil en un subproceso, para no dejar
# Game/SaveData/$player falsos ni el codec v21 instalado en la suite.
class TestAnilTrade < TinyTest::Case
  def test_guardado_y_menu_sin_combate
    probe = File.join($P2P_ROOT, "test", "anil_trade_probe.rb")
    interprete = ENV["P2P_PROBE_RUBY"].to_s
    interprete = p2p_ruby_exe if interprete.empty?
    salida = `#{interprete.inspect} #{probe.inspect} 2>&1`
    assert($?.exitstatus == 0 && salida.include?("PROBE OK"),
           "el subproceso fallo:\n#{salida.split("\n").last(15).join("\n")}")
  end
end
