# PokePeer Online - prueba del modo aleatorio DENTRO del juego (solo pruebas).
# NO forma parte del kit. Ejecuta el generador REAL de la Fabrica de Batalla
# (pbRandomPokemonFromRule con los datos de Pokemon Z) a traves de
# P2P::RandomTeam.build_pair y comprueba, con el codec real:
#   - que la misma semilla da los mismos dos equipos byte a byte aunque cambie
#     el entrenador local (los dos juegos de un combate tienen partidas
#     distintas); el hash queda en el log para comparar entre dos ejecuciones;
#   - ultimas evoluciones, nivel 50, movimientos y objetos coherentes, como
#     mucho 1 legendario y 1 mega por equipo, sin especies ni objetos repetidos;
#   - la pantalla de equipos (PREVIEW_SECONDS segundos, para capturarla).
#
# Uso, en una COPIA del juego (analysis\...):
#   mkxp.json: "preloadScript": ["ingame_random_test.rb"]
#   random_test.cfg junto a Game.exe (opcional):
#     src=D:/Dev/PokePeer/pokepeer-online/src/p2p   (por defecto P2P)
#     pairs=4          parejas de equipos (semillas seed, seed+1...)
#     seed=12345
#     preview=4        segundos de la pantalla de equipos (0 = no)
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

  def self.trainer(name, id, secret)
    t = PokeBattle_Trainer.new(name, 0)
    t.id = id
    t.secretID = secret if t.respond_to?(:secretID=)
    t
  end

  def self.describe(p, data)
    moves = p.moves.map { |m| m && m.id > 0 ? (PBMoves.getName(m.id) rescue m.id) : nil }.compact
    ability = (PBAbilities.getName(p.ability) rescue p.ability)
    item = p.item > 0 ? (PBItems.getName(p.item) rescue p.item) : "-"
    form = p.instance_variable_get("@form").to_i
    extra = []
    extra << "forma #{form}" if form > 0
    extra << "MEGA" if P2P::RandomTeam.mega?(p, data)
    extra << "legendario" if data.legendary?(p.species)
    "#{PBSpecies.getName(p.species)} [#{moves.join('/')}] @#{item} (#{ability})" +
      (extra.empty? ? "" : " {#{extra.join(', ')}}")
  end

  def self.validate(team, data, label)
    check(team.size == 6, "#{label}: #{team.size} Pokemon")
    check(team.map { |p| p.species }.uniq.size == 6, "#{label}: especies repetidas")
    items = team.map { |p| p.item }.select { |i| i > 0 }
    check(items.uniq.size == items.size, "#{label}: objetos repetidos")
    check(team.select { |p| data.legendary?(p.species) }.size <= 1, "#{label}: mas de un legendario")
    check(team.select { |p| P2P::RandomTeam.mega?(p, data) }.size <= 1, "#{label}: mas de una mega")
    relaxed = 0
    team.each do |p|
      name = PBSpecies.getName(p.species)
      check(data.fully_evolved?(p.species), "#{name} aun evoluciona")
      check(p.level == 50, "#{name} a nivel #{p.level}")
      check(p.ev.max <= 252 && p.ev.inject(0) { |s, x| s + x } <= 510, "#{name}: EVs #{p.ev.inspect}")
      ids = P2P::RandomTeam.move_ids(p)
      types = P2P::RandomTeam.types_of(p)
      unless P2P::RandomTeam.moveset_ok?(ids, types, data)
        relaxed += 1
        check(P2P::RandomTeam.moveset_ok?(ids, types, data, true) ||
              data.legal_moves(p.species).none? { |id| P2P::RandomTeam.damaging?(data.move(id)) },
              "#{name}: movimientos sin sentido #{ids.inspect}")
      end
      check(p.item == 0 || P2P::RandomTeam.mega?(p, data) || P2P::RandomTeam.item_fits?(p.item, p, data),
            "#{name}: objeto #{p.item} no encaja")
      P2P::PokemonCodec.check(p)
    end
    relaxed
  end

  def self.run
    src = cfg["src"] || "P2P"
    ["core.rb", "protocol.rb", "pokemon_codec.rb", "battle.rb", "random_team.rb",
     "battle_engine.rb"].each { |f| load File.join(src, f) }
    P2P::RandomTeam.log = proc { |line| log(line) }
    check(P2P::RandomTeam.available?, "no estan las funciones de la Fabrica de Batalla")
    a = [1]
    a + [2]
    log("Array#+ modifica el receptor: #{a.size == 2}")
    # Sin partida cargada: el reto aleatorio de Z mira $PokemonGlobal en
    # getAbilityList (248 - RandomMain.rb:1154).
    $PokemonGlobal ||= PokemonGlobalMetadata.new
    data = P2P::RandomTeam::GameData.new
    owners = [{ :name => "Rojo", :id => 11111 }, { :name => "Azul", :id => 22222 }]
    seed = (cfg["seed"] || "12345").to_i
    pairs = (cfg["pairs"] || "4").to_i
    relaxed = 0
    first = nil
    pairs.times do |n|
      s = seed + n
      $Trainer = trainer("Prueba", 1000 + n, 7)
      $game_switches = nil
      t0 = Time.now
      ticks = 0
      pair = P2P::RandomTeam.build_pair(:seed => s, :owners => owners,
        :tick => proc { ticks += 1; Graphics.update; rand(100) })
      dt = Time.now - t0
      # Otra "partida": otro entrenador, otro secretID y el reto aleatorio de
      # Z encendido. Debe salir exactamente lo mismo.
      $Trainer = trainer("Otra", 99999, 12345)
      if defined?(Game_Switches)
        $game_switches = Game_Switches.new
        $game_switches[409] = true
      end
      again = P2P::RandomTeam.build_pair(:seed => s, :owners => owners)
      check(again[:host_blob] == pair[:host_blob] && again[:guest_blob] == pair[:guest_blob],
            "semilla #{s}: con otro entrenador los equipos salieron distintos")
      check($game_switches.nil? || $game_switches[409] == true, "el 409 no se restauro")
      check(P2P::RandomTeam.active_rng.nil?, "el rand del juego sigue desviado")
      relaxed += validate(pair[:host], data, "anfitrion #{s}")
      relaxed += validate(pair[:guest], data, "invitado #{s}")
      host_hash = P2P::BattleDigest.fnv(pair[:host_blob])
      guest_hash = P2P::BattleDigest.fnv(pair[:guest_blob])
      bst = (0...6).map { |i| data.bst(pair[:host][i].species) - data.bst(pair[:guest][i].species) }
      log(sprintf("PAR semilla=%d hash=%s/%s %.2f s, %d intentos, diferencias BST %s",
                  s, host_hash, guest_hash, dt, ticks, bst.inspect))
      log("  anfitrion: " + pair[:host].map { |p| describe(p, data) }.join("; "))
      log("  invitado:  " + pair[:guest].map { |p| describe(p, data) }.join("; "))
      first ||= pair
    end
    log("Pokemon con set relajado: #{relaxed}")
    seconds = (cfg["preview"] || "4").to_i
    if seconds > 0 && first
      P2P::BattleGame.send(:remove_const, :PREVIEW_SECONDS)
      P2P::BattleGame.const_set(:PREVIEW_SECONDS, seconds)
      P2P::BattleGame.team_preview_screen(first[:host], first[:guest], "Azul")
      log("pantalla de equipos mostrada #{seconds} s")
    end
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
