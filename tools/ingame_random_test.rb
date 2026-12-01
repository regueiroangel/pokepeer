# PokePeer Online - prueba del modo aleatorio DENTRO del juego (solo pruebas).
# NO forma parte del kit. Ejecuta el generador REAL de la Fabrica de Batalla
# (pbRandomPokemonFromRule con los datos de Pokemon Z) a traves de
# P2P::RandomTeam y pasa cada equipo por el codec real (P2P::PokemonCodec).
#
# Uso, en una COPIA del juego (analysis\...):
#   mkxp.json: "preloadScript": ["ingame_random_test.rb"]
#   random_test.cfg junto a Game.exe (opcional):
#     src=D:/Dev/PokePeer/pokepeer-online/src/p2p   (por defecto P2P)
#     teams=5
# Resultado en random_test.log junto a Game.exe; termina con "RANDOM OK" o
# "RANDOM FALLO" y cierra el juego. No carga ninguna partida ni guarda nada.
module P2PRandomTest
  def self.cfg
    return @cfg if @cfg
    @cfg = {}
    if File.exist?("random_test.cfg")
      File.readlines("random_test.cfg").each do |line|
        key, value = line.strip.split("=", 2)
        @cfg[key] = value.to_s if key && !key.empty?
      end
    end
    @cfg
  end

  def self.log(message)
    File.open("random_test.log", "a") { |f| f.puts(message.to_s) }
  rescue Exception
  end

  def self.check(condition, message)
    raise "FALLO: #{message}" unless condition
  end

  def self.run
    src = cfg["src"] || "P2P"
    ["core.rb", "protocol.rb", "pokemon_codec.rb", "battle.rb", "random_team.rb"].each do |f|
      load File.join(src, f)
    end
    P2P::RandomTeam.log = proc { |line| log(line) }
    check(P2P::RandomTeam.available?, "no estan las funciones de la Fabrica de Batalla")
    # Rarezas de este motor que afectan al codigo del mod.
    a = [1]
    a + [2]
    s = "a"
    s + "b"
    log("Array#+ modifica el receptor: #{a.size == 2}; String#+: #{s.size == 2}")
    # Sin partida cargada no hay $Trainer, y leer la forma de un Pokemon
    # (124 - Pokemon_MultipleForms.rb:8 -> pbSeenForm) lo necesita.
    $Trainer ||= PokeBattle_Trainer.new("Prueba", 0)
    teams = (cfg["teams"] || "5").to_i
    especies = {}
    teams.times do |n|
      # La mitad de las veces con el reto aleatorio de Z encendido: el
      # interruptor se apaga al generar y lo que sale sigue siendo valido.
      if n.odd? && defined?(Game_Switches)
        $game_switches = Game_Switches.new
        $game_switches[409] = true
      else
        $game_switches = nil
      end
      t0 = Time.now
      ticks = 0
      team = P2P::RandomTeam.build(:tick => proc { ticks += 1; Graphics.update })
      dt = Time.now - t0
      check(team[:team].size == 6, "equipo de #{team[:team].size}")
      copia = P2P::BattleTeam.decode(team[:blob])
      check(copia.size == 6, "el blob no se decodifica entero")
      team[:team].each do |p|
        check(pbGetEvolvedFormData(p.species).empty?, "#{p.name} aun evoluciona")
        check(p.level == 50, "#{p.name} a nivel #{p.level}")
        check(p.ev.max <= 252 && p.ev.inject(0) { |s, x| s + x } <= 510, "EVs #{p.ev.inspect}")
        check(p.moves.any? { |m| m && m.id > 0 }, "#{p.name} sin movimientos")
        P2P::PokemonCodec.check(p)
        especies[p.species] = true
      end
      check(team[:team].map { |p| p.species }.uniq.size == 6, "especies repetidas")
      if $game_switches
        check($game_switches[409] == true, "el 409 no se restauro")
      end
      log(sprintf("equipo %d (%s, 409 %s): %.2f s, %d intentos: %s", n + 1,
                  n.odd? ? "reto aleatorio de Z encendido" : "normal",
                  $game_switches ? "on" : "-", dt, ticks,
                  team[:team].map { |p|
                    "#{p.name} Nv#{p.level} [#{p.moves.map { |m| PBMoves.getName(m.id) rescue m.id }.join('/')}] " +
                    "@#{PBItems.getName(p.item) rescue p.item}"
                  }.join("; ")))
    end
    log("especies distintas: #{especies.size}")
    log("RANDOM OK")
  rescue Exception => error
    log("RANDOM FALLO: #{error.class}: #{error.message} | " +
        (error.backtrace || []).first(8).join(" | "))
  ensure
    exit
  end
end

class << Graphics
  alias_method :p2p_random_test_gu, :update
  def update(*args)
    if !$p2p_random_test_done && defined?(Scene_Intro) && defined?(pbRandomPokemonFromRule) &&
       defined?(PBSpecies)
      $p2p_random_test_done = true
      P2PRandomTest.run
    end
    p2p_random_test_gu(*args)
  end
end
