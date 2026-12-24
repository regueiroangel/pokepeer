# PokePeer Online - intercambio: flujo del menu, juego y pantallas
# (Ruby 1.8.7 compatible). Se carga en preload: las clases del juego solo
# se usan al llamar a los metodos, nunca al cargar el archivo.
#
#   Flow        el intercambio de principio a fin, bloqueante como las
#               pantallas del juego (la sesion sigue latiendo porque el
#               loader bombea el runtime en cada Graphics.update).
#   GameAdapter equipo, PC, Pokedex y guardado con copia de la partida real.
#   GameUi      pantallas del propio juego: seleccion del equipo, mensajes,
#               datos del Pokemon y la animacion de intercambio.
# Los tests usan un adaptador y una UI falsos con la misma interfaz.
module P2P
  module Trade
    class << self
      attr_writer :journal
    end

    # Una maquina por sesion: si la sesion cambia (otra conexion) se crea
    # otra y lo que quedara a medias de la anterior se olvida.
    def self.machine_for(runtime, journal = nil)
      session = runtime.session
      return nil unless session
      if @machine.nil? || !@machine.session.equal?(session)
        @machine = Machine.new(session, journal || journal(runtime), runtime.log)
        @notified = {}
      end
      @machine
    end

    def self.journal(runtime = nil)
      @journal ||= Journal.new(journal_dir, runtime ? runtime.log : nil)
    end

    def self.reset!
      @machine = nil
      @journal = nil
      @notified = {}
    end

    # Cada frame con el menu Online abierto: procesa lo que llegue y
    # reconcilia los intercambios pendientes con este jugador. Devuelve los
    # textos que hay que ensenar (show los muestra uno a uno).
    def self.menu_tick(runtime, game, show)
      return unless runtime.respond_to?(:session)
      session = runtime.session
      return unless session && session.connected?
      machine = machine_for(runtime)
      machine.update
      trader = Trader.new(machine, machine.journal, game, runtime.log)
      trader.recover_step!.each { |text| show.call(text) }
      remote = machine.remote
      if remote && remote[:pokemon] && !machine.local && !(@notified ||= {})[remote[:nonce]]
        @notified[remote[:nonce]] = true
        show.call("#{safe(machine.peer_name)} te ofrece a " +
                  "#{lookup('PBSpecies', remote[:pokemon].instance_variable_get('@species')) || 'un Pokemon'}. " +
                  "Elige Intercambiar para verlo.")
      end
    rescue Exception => error
      runtime.log.call("P2P Trade error en el menu: #{error.class}: #{error.message} | " +
                       (error.backtrace || []).first(4).join(" | ")) if
        runtime.respond_to?(:log) && runtime.log
    end

    # =========================================================================
    class Flow
      WAIT_GO = 60.0     # invitado: maximo esperando a que el anfitrion guarde
      WAIT_DONE = 10.0   # anfitrion: maximo esperando el HECHO del invitado
      WAIT_RECOVER = 5.0 # maximo esperando la respuesta sobre un pendiente

      def initialize(runtime, ui, game, opts = {})
        @runtime = runtime
        @ui = ui
        @game = game
        @log = runtime.log
        @journal = opts[:journal]
      end

      # Devuelve el texto de estado para el menu.
      def run
        session = @runtime.session
        unless session && session.connected?
          return "Para intercambiar tienes que estar conectado con otro jugador."
        end
        problem = @game.respond_to?(:ready_problem) ? @game.ready_problem : nil
        return problem if problem
        @machine = Trade.machine_for(@runtime, @journal)
        @journal = @machine.journal
        @trader = Trader.new(@machine, @journal, @game, @log)
        @machine.update
        settle_pending
        @machine.reset if @machine.committing? # restos de un intento anterior
        log("abre Intercambiar con #{peer}")
        loop do
          reason = @machine.cancel_reason
          slot = choose
          # Lo que llego mientras estaba en la pantalla del equipo.
          @machine.update
          if slot.nil?
            @machine.cancel("#{me} no eligio ningun Pokemon") if @machine.remote_offer?
            return finish("Intercambio cancelado.")
          end
          # Mientras elegia, el otro cancelo o su Pokemon no vale: ofrecer
          # borra el motivo, asi que se ensena antes.
          news = @machine.cancel_reason
          @ui.message(Trade.safe(news) + ".") if news && !news.equal?(reason)
          problem = @trader.offer(slot)
          if problem
            @ui.message("No puedes intercambiar este Pokemon: #{problem}.")
            next
          end
          result = negotiate
          next if result == :change
          return result if result.is_a?(String)
          return commit
        end
      rescue Exception => error
        log("ERROR en el intercambio: #{error.class}: #{error.message} | " +
            (error.backtrace || []).first(6).join(" | "))
        begin
          @machine.cancel("error en el juego de #{me}") if @machine && !@machine.committing?
        rescue Exception
        end
        finish("Error en el intercambio (#{error.message}). Detalles en P2P/p2p.log.")
      end

      private

      def me
        Trade.safe(@game.trainer_name)
      end

      def peer
        Trade.safe(@machine.peer_name)
      end

      def pump
        @machine.update
      end

      def connected?
        @machine.connected?
      end

      def choose
        @ui.choose_pokemon(@game.party, proc { |slot| @trader.offer_problem(slot) })
      end

      # Antes de elegir se cierra lo que quedo a medias con este jugador. Si
      # no contesta (no tiene abierto el menu Online) se sigue: el Pokemon
      # comprometido no se puede ofrecer (Trader#offer_problem).
      def settle_pending
        notes = @trader.recover_step!
        if @trader.unresolved?
          @ui.wait("Terminando el intercambio pendiente con #{peer}...", :limit => WAIT_RECOVER) do
            pump
            notes.concat(@trader.recover_step!)
            !@trader.unresolved? || !connected?
          end
        end
        notes.each { |text| @ui.message(text) }
      end

      # Hasta que los dos aceptan. :commit, :change o un texto final.
      def negotiate
        loop do
          unless @machine.remote_offer?
            result = @ui.wait("Esperando a que #{peer} elija un Pokemon...\n" +
                              "(Pidele que elija Intercambiar en su menu Online. " +
                              "B para cancelar.)", :cancel => true) do
              pump
              @machine.remote_offer? || @machine.cancel_reason || !connected?
            end
            return interrupted unless connected?
            return cancelled if @machine.cancel_reason
            if result == :cancel
              @machine.cancel("#{me} cancelo el intercambio")
              return finish("Intercambio cancelado.")
            end
          end
          reviewed = @machine.remote[:nonce]
          choice = @ui.review(@machine.remote[:pokemon], @machine.local[:pokemon], peer)
          pump
          return interrupted unless connected?
          return cancelled if @machine.cancel_reason
          case choice
          when :change
            return :change
          when :accept
            unless @machine.remote && @machine.remote[:nonce] == reviewed
              @ui.message("#{peer} ha cambiado su oferta.")
              next
            end
            @machine.accept
            result = @ui.wait("Esperando a que #{peer} acepte...\n(B para cancelar.)",
                              :cancel => true) do
              pump
              @machine.committing? || @machine.cancel_reason || !connected? ||
                @machine.remote.nil? || @machine.remote[:nonce] != reviewed
            end
            return :commit if @machine.committing?
            return interrupted unless connected?
            return cancelled if @machine.cancel_reason
            if result == :cancel
              @machine.cancel("#{me} cancelo el intercambio")
              return finish("Intercambio cancelado.")
            end
            @ui.message("#{peer} ha cambiado su oferta.")
          else
            @machine.cancel("#{me} rechazo la oferta")
            return finish("Intercambio cancelado.")
          end
        end
      end

      def commit
        @machine.host? ? commit_host : commit_guest
      end

      def commit_host
        result = @ui.wait("Cerrando el intercambio con #{peer}...", :cancel => true) do
          pump
          @machine.peer_prepared? || @machine.cancel_reason || !connected?
        end
        unless @machine.peer_prepared?
          return interrupted unless connected?
          return cancelled if @machine.cancel_reason
          @machine.cancel("#{me} cancelo el intercambio") if result == :cancel
          return finish("Intercambio cancelado.")
        end
        given = @machine.local[:pokemon]
        received = @trader.host_decide!
        unless received
          @ui.message("No se pudo guardar la partida, asi que el intercambio se ha anulado. " +
                      "Nadie pierde nada. Revisa P2P/p2p.log.")
          return finish("Intercambio anulado: no se pudo guardar.")
        end
        trade = @machine.trade_id
        animate(given, received)
        @ui.wait("Esperando la confirmacion de #{peer}...", :limit => WAIT_DONE) do
          pump
          @machine.peer_done? || !connected?
        end
        if @machine.peer_done?
          @trader.host_finish!
          @machine.reset
          return finish("Intercambio completado con #{peer}. Partida guardada.")
        end
        log("#{trade}: sin HECHO de #{peer}; queda pendiente (guardado)")
        @machine.reset
        finish("Intercambio hecho y guardado. Falta que #{peer} confirme: se " +
               "comprobara solo la proxima vez que os conecteis.")
      end

      def commit_guest
        trade = @machine.trade_id
        given = @machine.local[:pokemon]
        @trader.guest_prepare!
        @ui.wait("Cerrando el intercambio con #{peer}...\nNo cierres el juego.",
                 :limit => WAIT_GO) do
          pump
          @machine.go? || @machine.cancel_reason || !connected?
        end
        if @machine.go?
          received, saved = @trader.guest_finish!
          animate(given, received)
          @machine.reset
          return finish("Intercambio completado con #{peer}. Partida guardada.") if saved
          @ui.message("El intercambio se ha hecho pero NO se pudo guardar la partida. " +
                      "Guarda la partida ahora.")
          return finish("Intercambio hecho; guarda la partida.")
        end
        if @machine.cancel_reason
          reason = @machine.cancel_reason
          @trader.guest_abort!(@machine.aborted_trade || trade)
          @machine.clear_aborted
          @ui.message(reason + ".")
          return finish("Intercambio cancelado.")
        end
        log("#{trade}: sin respuesta de #{peer} tras PREPARADO; queda pendiente")
        @ui.message("Se perdio la conexion mientras se cerraba el intercambio. Por ahora " +
                    "conservas tu Pokemon. El intercambio queda pendiente: se completara o " +
                    "se anulara solo la proxima vez que te conectes con #{peer}.")
        finish("Intercambio pendiente con #{peer}.")
      end

      # Animacion del juego y evolucion por intercambio (la hace la propia
      # escena en pbEndScreen, 147 - PScreen_Trading.rb:143-152). Si
      # evoluciona, se guarda otra vez.
      def animate(given, received)
        species = received.instance_variable_get("@species")
        begin
          @ui.animation(given, received, peer)
        rescue Exception => error
          log("animacion fallida: #{error.class}: #{error.message}")
        end
        if received.instance_variable_get("@species") != species
          log("evoluciona por intercambio: #{PokemonCodec.species_label(received)}")
          @game.register(received)
          log("guardado tras evolucionar: #{@game.save! ? 'ok' : 'FALLO'}")
        end
      end

      def interrupted
        @machine.reset
        @ui.message("Se perdio la conexion con #{peer}. No se ha intercambiado nada.")
        finish("Intercambio cancelado: sin conexion.")
      end

      def cancelled
        reason = @machine.cancel_reason
        @machine.reset
        @ui.message(Trade.safe(reason) + ".")
        finish("Intercambio cancelado.")
      end

      def finish(text)
        log("fin: #{text}")
        text
      end

      def log(message)
        @log.call("P2P Trade " + message) if @log
      rescue Exception
      end
    end

    # =========================================================================
    # Juego real. Referencias:
    #   $Trainer.party / seen / owned            113 - PokeBattle_Trainer.rb
    #   $PokemonStorage[caja, i], maxBoxes,
    #     maxPokemon, pbStoreCaught               145 - PScreen_Storage.rb:47-190
    #   pbSeenForm                                172 - PSystem_Utilities NUEVO.rb:1902
    #   pbSave y nombre del archivo por la
    #     ranura $game_variables[99]              143 - PScreen_Save.rb:160-198
    #   RTP.getSaveFileName                       051 - SpriteWindow.rb:594
    # =========================================================================
    class GameAdapter
      BACKUPS_MAX = 10

      def initialize(opts = {})
        @backup_dir = opts[:backup_dir] ||
          File.join(defined?(P2P::Loader) ? P2P::Loader.dir : "P2P", "copias")
        @log = opts[:log]
      end

      def trainer_id
        $Trainer.id.to_i
      end

      def trainer_name
        $Trainer.name.to_s
      end

      def save_slot
        ($game_variables[99] rescue 0).to_i
      end

      def party
        $Trainer.party
      end

      def find(identity)
        party.each_with_index do |pkmn, i|
          return [:party, i] if pkmn && PokemonCodec.identity(pkmn) == identity
        end
        storage = $PokemonStorage
        return nil unless storage
        storage.maxBoxes.times do |box|
          storage.maxPokemon(box).times do |i|
            pkmn = storage[box, i]
            return [box, i] if pkmn && PokemonCodec.identity(pkmn) == identity
          end
        end
        nil
      end

      def get(place)
        place[0] == :party ? party[place[1]] : $PokemonStorage[place[0], place[1]]
      end

      def put(place, pkmn)
        if place[0] == :party
          party[place[1]] = pkmn
        else
          $PokemonStorage[place[0], place[1]] = pkmn
        end
      end

      # Al equipo si cabe; si no, al PC como una captura.
      def add(pkmn)
        if party.length < 6
          party.push(pkmn)
          return [:party, party.length - 1]
        end
        box = $PokemonStorage.pbStoreCaught(pkmn)
        return nil if box.nil? || box < 0
        find(PokemonCodec.identity(pkmn))
      end

      def register(pkmn)
        species = pkmn.species
        $Trainer.seen[species] = true
        $Trainer.owned[species] = true
        pbSeenForm(pkmn) if Object.private_method_defined?(:pbSeenForm) ||
                            Object.method_defined?(:pbSeenForm)
      end

      # Copia de seguridad de la partida actual en P2P\copias y pbSave.
      def save!
        backup!
        ok = pbSave
        log("pbSave: #{ok ? 'ok' : 'FALLO'}")
        !!ok
      rescue Exception => error
        log("pbSave lanzo #{error.class}: #{error.message}")
        false
      end

      # Mismo nombre que usa pbSave (143 - PScreen_Save.rb:162-166).
      def save_file
        slot = save_slot
        name = slot > 1 ? "Game_#{slot}.rxdata" : "Game.rxdata"
        RTP.getSaveFileName(name)
      end

      def backup!
        source = save_file
        return nil unless File.exist?(source)
        Dir.mkdir(File.dirname(@backup_dir)) unless File.directory?(File.dirname(@backup_dir))
        Dir.mkdir(@backup_dir) unless File.directory?(@backup_dir)
        stamp = Time.now.strftime("%Y%m%d-%H%M%S")
        target = File.join(@backup_dir, "#{File.basename(source)}.#{stamp}.bak")
        File.open(source, "rb") do |input|
          File.open(target, "wb") do |output|
            while (chunk = input.read(65536))
              output.write(chunk)
            end
          end
        end
        log("copia de la partida: #{target}")
        old = Dir[File.join(@backup_dir, "#{File.basename(source)}.*.bak")].sort
        old[0, [old.size - BACKUPS_MAX, 0].max].each { |file| File.delete(file) rescue nil }
        target
      rescue Exception => error
        log("no se pudo copiar la partida: #{error.class}: #{error.message}")
        nil
      end

      def log(message)
        logger = @log || (defined?(P2P::Runtime) ? P2P::Runtime.instance.log : nil)
        logger.call("P2P Trade " + message) if logger
      rescue Exception
      end
    end

    # =========================================================================
    # Pantallas del juego:
    #   PokemonScreen#pbChooseAblePokemon   134 - PScreen_Party.rb:1146
    #   Kernel.pbMessage (con opciones)      053 - Messages.rb:996
    #   PokemonSummary#pbStartScreen         135 - PScreen_Summary.rb:1159
    #   PokemonTradeScene                    147 - PScreen_Trading.rb:28/143/157
    #   pbFadeOutIn / pbFadeOutInWithMusic   051 - SpriteWindow.rb:1235,
    #                                        172 - PSystem_Utilities NUEVO.rb:878
    # =========================================================================
    class GameUi
      REVIEW = ["Aceptar", "Ver sus datos", "Cambiar mi Pokemon", "Cancelar"]

      def message(text)
        Kernel.pbMessage(text.to_s)
      end

      # Indice elegido o nil. problem.call(i) da el motivo si no se puede
      # (se deja elegir igual y el flujo explica por que no).
      def choose_pokemon(party, problem)
        chosen = -1
        pbFadeOutIn(99999) do
          scene = PokemonScreen_Scene.new
          screen = PokemonScreen.new(scene, party)
          able = proc do |pkmn|
            index = nil
            party.each_with_index { |other, i| index = i if other.equal?(pkmn) }
            index && problem.call(index).nil?
          end
          chosen = screen.pbChooseAblePokemon(able, true)
        end
        chosen.to_i >= 0 ? chosen.to_i : nil
      end

      # Ventana con texto y bucle de frames hasta que el bloque sea cierto.
      # :cancel => true deja salir con B; :limit => segundos.
      def wait(text, opts = {})
        window = nil
        begin
          if defined?(Window_UnformattedTextPokemon) &&
             Window_UnformattedTextPokemon.respond_to?(:newWithSize)
            window = Window_UnformattedTextPokemon.newWithSize(text.to_s, 0,
              Graphics.height - 128, Graphics.width, 128)
            window.z = 99999 if window.respond_to?(:z=)
          end
          start = Time.now.to_f
          loop do
            Graphics.update
            Input.update
            return :ok if yield
            return :cancel if opts[:cancel] && Input.trigger?(Input::B)
            return :timeout if opts[:limit] && Time.now.to_f - start > opts[:limit]
          end
        ensure
          window.dispose if window
        end
      end

      # :accept, :change o :cancel.
      def review(remote, local, peer_name)
        loop do
          text = "#{peer_name} ofrece:\n#{Trade.describe(remote)}\n" +
                 "A cambio de tu #{Trade.safe(local.name)}."
          choice = if defined?(P2P::Game) && P2P::Game.respond_to?(:call)
                     P2P::Game.call(:pbMessage, text, REVIEW, REVIEW.length)
                   else
                     Kernel.pbMessage(text, REVIEW, REVIEW.length)
                   end
          case choice
          when 0 then return :accept
          when 1 then summary(remote)
          when 2 then return :change
          else return :cancel
          end
        end
      end

      def summary(pkmn)
        pbFadeOutIn(99999) do
          scene = PokemonSummaryScene.new
          screen = PokemonSummary.new(scene)
          screen.pbStartScreen([pkmn], 0)
        end
      end

      # Animacion del juego sin pbStartTrade: pbStartTrade pone de OT al otro
      # jugador con un ID inventado (setForeignID, 147:185-192) y aqui el
      # Pokemon recibido conserva su OT e ID reales.
      def animation(given, received, peer_name)
        pbFadeOutInWithMusic(99999) do
          scene = PokemonTradeScene.new
          scene.pbStartScreen(given, received, $Trainer.name, peer_name)
          scene.pbTrade
          scene.pbEndScreen
        end
      end
    end
  end
end
