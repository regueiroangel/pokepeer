# PokePeer Online - intercambio de Pokemon (Ruby 1.8.7 compatible)
# Logica pura: protocolo, maquina de estados, diario en disco y operaciones
# de commit y recuperacion. No toca clases RGSS: el juego entra por un
# adaptador (GameAdapter en trade_ui.rb; uno falso en los tests).
#
# Protocolo (tipos 20-29; la base comun esta en session.rb/pokemon_codec.rb):
#   TRADE_OFFER   20  blob (send_bulk): nonce + Pokemon codificado
#   TRADE_ACCEPT  21  trade, hash de mi oferta, hash de la suya
#   TRADE_CANCEL  22  nonce de mi oferta (o ""), motivo
#   TRADE_COMMIT  23  trade, paso (1 PREPARADO, 2 ADELANTE, 3 HECHO)
#   TRADE_RECOVER 24  trade, estado, pregunta(1)/respuesta(0)
#
# Confirmacion en dos fases con el ANFITRION como coordinador (ver
# docs/intercambio.md):
#   1. Los dos ofrecen y los dos aceptan EXACTAMENTE el par de ofertas
#      (hashes en TRADE_ACCEPT).
#   2. Invitado: escribe el diario "preparado" (con los dos Pokemon) y
#      manda PREPARADO. Desde aqui ya no puede echarse atras.
#   3. Anfitrion: al recibir PREPARADO escribe "decidido" (la decision),
#      aplica, hace copia de seguridad y guarda, pasa a "guardado" y manda
#      ADELANTE. Si no puede guardar, deshace y cancela (aun no decidio
#      nada que el otro haya aplicado).
#   4. Invitado: al recibir ADELANTE aplica, guarda, cierra su diario y
#      manda HECHO. Anfitrion: con HECHO cierra el suyo.
# Si la conexion se cae en medio, el diario queda en P2P\intercambios\ y
# se reconcilia (TRADE_RECOVER) la siguiente vez que se conecten los dos.
module P2P
  module Trade
    OFFER   = Protocol::TRADE_OFFER
    ACCEPT  = Protocol::TRADE_ACCEPT
    CANCEL  = Protocol::TRADE_CANCEL
    COMMIT  = Protocol::TRADE_COMMIT
    RECOVER = 24
    TYPES = [OFFER, ACCEPT, CANCEL, COMMIT, RECOVER]

    Protocol.register(OFFER, "TRADE_OFFER")
    Protocol.register(ACCEPT, "TRADE_ACCEPT", [["trade", :s], ["mine", :s], ["theirs", :s]])
    Protocol.register(CANCEL, "TRADE_CANCEL", [["nonce", :s], ["reason", :s]])
    Protocol.register(COMMIT, "TRADE_COMMIT", [["trade", :s], ["step", :i]])
    Protocol.register(RECOVER, "TRADE_RECOVER", [["trade", :s], ["state", :s], ["ask", :i]])

    OFFER_SCHEMA = [["nonce", :s], ["pokemon", :s]]

    PREPARED = 1
    GO = 2
    DONE = 3

    # Estados del diario.
    S_PREPARED = "preparado"   # invitado: oferta aceptada, esperando ADELANTE
    S_DECIDED  = "decidido"    # anfitrion: decidido, puede que sin guardar
    S_SAVED    = "guardado"    # anfitrion: guardado, falta el HECHO del otro
    # Respuestas de TRADE_RECOVER ademas de los anteriores.
    S_DONE     = "hecho"
    S_VOID     = "anulado"
    S_UNKNOWN  = "desconocido"
    STATES = [S_PREPARED, S_DECIDED, S_SAVED, S_DONE, S_VOID, S_UNKNOWN]

    NONCE = /\A[0-9a-f]{8,32}\z/
    TRADE_ID = /\A[0-9a-f]{8,32}-[0-9a-f]{8,32}\z/

    # FNV-1a de 32 bits del blob con su longitud: liga la aceptacion a un
    # Pokemon concreto (no es seguridad: el otro puede mandar lo que quiera).
    def self.digest(data)
      value = 2166136261
      Protocol.binary(data).each_byte do |byte|
        value = ((value ^ byte) * 16777619) & 0xFFFFFFFF
      end
      sprintf("%08x%x", value, Protocol.bytesize(data))
    end

    def self.new_nonce
      bytes = defined?(P2P::Crypto) ? P2P::Crypto.random_bytes(8) : nil
      bytes ||= (0...8).map { rand(256) }.pack("C*")
      Protocol.binary(bytes).unpack("H*")[0]
    end

    def self.hex(text)
      Protocol.binary(text.to_s).unpack("H*")[0]
    end

    def self.unhex(text)
      raise Error, "hexadecimal no valido" unless text.to_s =~ /\A([0-9a-f]{2})*\z/
      [text.to_s].pack("H*")
    end

    # UTF-8 en Ruby 3 (nombres de entrenador en los mensajes y el diario).
    def self.utf8(bytes)
      value = bytes.to_s.dup
      value.force_encoding("UTF-8") if value.respond_to?(:force_encoding)
      value
    end

    # Comprobaciones de un Pokemon RECIBIDO (las del codec son de datos;
    # estas son reglas del intercambio).
    def self.receive_problem(pkmn)
      return "es un huevo (los huevos no se pueden intercambiar)" if egg?(pkmn)
      return "es un Pokemon oscuro" if shadow?(pkmn)
      return P2P::Anil.receive_problem(pkmn) if anil?
      nil
    end

    def self.anil?
      defined?(P2P::Anil) && P2P::Anil.active? ? true : false
    end

    # @eggsteps es de v16 (Z); v21 (Anil) usa @steps_to_hatch.
    def self.egg?(pkmn)
      pkmn.instance_variable_get("@eggsteps").to_i > 0 ||
        pkmn.instance_variable_get("@steps_to_hatch").to_i > 0
    end

    def self.shadow?(pkmn)
      return !!pkmn.isShadow? if pkmn.respond_to?(:isShadow?)
      return !!pkmn.shadowPokemon? if pkmn.respond_to?(:shadowPokemon?)
      !!pkmn.instance_variable_get("@shadow")
    rescue Exception
      false
    end

    # =========================================================================
    # Diario en disco: P2P\intercambios\pendiente-<trade>.txt + historial.txt
    # Texto clave=valor; blobs y nombres en hexadecimal. Sin Marshal.
    # =========================================================================
    class Journal
      KEYS = ["version", "trade", "role", "state", "peer_id", "peer_name",
              "me_id", "me_name", "save_slot", "slot", "given_id", "given",
              "received_id", "received", "time"]
      HEX_KEYS = ["peer_name", "me_name", "given", "received"]
      INT_KEYS = ["version", "peer_id", "me_id", "save_slot", "slot", "time"]
      HISTORY_MAX = 200

      attr_reader :dir

      def initialize(dir, log = nil)
        @dir = dir
        @log = log
      end

      def path(trade)
        File.join(@dir, "pendiente-#{trade}.txt")
      end

      def history_path
        File.join(@dir, "historial.txt")
      end

      # entry: Hash con KEYS (sin hex). Escritura casi atomica: .tmp y
      # rename, para no dejar un diario a medias si el juego se cierra.
      def write(entry)
        raise Error, "trade no valido" unless entry["trade"].to_s =~ TRADE_ID
        ensure_dir
        lines = KEYS.map do |key|
          value = entry[key]
          value = Trade.hex(value) if HEX_KEYS.include?(key)
          "#{key}=#{value}"
        end
        target = path(entry["trade"])
        tmp = target + ".tmp"
        File.open(tmp, "wb") { |file| file.write(lines.join("\n") + "\n") }
        File.delete(target) if File.exist?(target)
        File.rename(tmp, target)
        log("diario #{entry['trade']}: #{entry['state']}")
        entry
      end

      def update(trade, state)
        entry = find(trade)
        raise Error, "no hay diario de #{trade}" unless entry
        entry["state"] = state
        write(entry)
      end

      # Si el juego se cerro entre borrar el diario viejo y renombrar el
      # nuevo (write), solo queda el .tmp, que ya estaba completo: vale.
      def find(trade)
        return nil unless trade.to_s =~ TRADE_ID
        file = path(trade)
        file += ".tmp" if !File.exist?(file) && File.exist?(file + ".tmp")
        return nil unless File.exist?(file)
        read(file)
      end

      # Diarios pendientes legibles (los rotos se registran y se ignoran).
      def pending
        return [] unless File.directory?(@dir)
        files = Dir[File.join(@dir, "pendiente-*.txt")]
        Dir[File.join(@dir, "pendiente-*.txt.tmp")].each do |tmp|
          files << tmp unless File.exist?(tmp.sub(/\.tmp\z/, ""))
        end
        files.sort.map { |file| read(file) }.compact
      end

      # Cierra el diario: fuera el pendiente y una linea en el historial.
      def finish(trade, note = "")
        close(trade, S_DONE, note)
      end

      # Anula: el intercambio no se hizo (nadie cambio nada).
      def discard(trade, note = "")
        close(trade, S_VOID, note)
      end

      # Estado de un intercambio para contestar a TRADE_RECOVER.
      def state_of(trade)
        entry = find(trade)
        return entry["state"] if entry
        found = history_state(trade)
        found || S_UNKNOWN
      end

      def history_state(trade)
        return nil unless File.exist?(history_path)
        state = nil
        File.open(history_path, "rb") do |file|
          file.each_line do |line|
            parts = line.split(" ")
            state = parts[3] if parts[2] == trade.to_s
          end
        end
        [S_DONE, S_VOID].include?(state) ? state : nil
      rescue Exception
        nil
      end

      private

      def close(trade, state, note)
        ensure_dir
        file = path(trade)
        File.delete(file) if File.exist?(file)
        File.delete(file + ".tmp") if File.exist?(file + ".tmp")
        line = "#{Time.now.strftime('%Y-%m-%d %H:%M:%S')} #{trade} #{state} #{note.to_s.gsub(/\s+/, '_')}"
        File.open(history_path, "ab") { |out| out.write(line + "\n") }
        trim_history
        log("diario #{trade}: #{state} #{note}")
        true
      end

      def trim_history
        lines = File.open(history_path, "rb") { |f| f.readlines }
        return if lines.size <= HISTORY_MAX
        File.open(history_path, "wb") { |f| f.write(lines[-HISTORY_MAX..-1].join) }
      rescue Exception
      end

      def read(file)
        entry = {}
        File.open(file, "rb") do |io|
          io.each_line do |line|
            key, value = line.chomp.split("=", 2)
            next unless KEYS.include?(key)
            value = value.to_s
            if HEX_KEYS.include?(key)
              value = Trade.unhex(value)
              value = Trade.utf8(value) if key =~ /name/
            elsif INT_KEYS.include?(key)
              raise Error, "#{key} no es un numero" unless value =~ /\A-?\d+\z/
              value = value.to_i
            end
            entry[key] = value
          end
        end
        raise Error, "faltan campos" unless KEYS.all? { |key| entry.has_key?(key) }
        raise Error, "trade no valido" unless entry["trade"] =~ TRADE_ID
        raise Error, "estado no valido" unless [S_PREPARED, S_DECIDED, S_SAVED].include?(entry["state"])
        entry
      rescue Exception => error
        log("diario ilegible #{File.basename(file)}: #{error.message}")
        nil
      end

      def ensure_dir
        parent = File.dirname(@dir)
        Dir.mkdir(parent) if parent != "." && !File.directory?(parent)
        Dir.mkdir(@dir) unless File.directory?(@dir)
      end

      def log(message)
        @log.call("P2P Trade " + message) if @log
      rescue Exception
      end
    end

    # =========================================================================
    # Maquina de estados del protocolo para UNA sesion. Solo red y memoria:
    # las operaciones con el juego (aplicar, guardar) las hace Trader.
    # =========================================================================
    class Machine
      attr_reader :session, :local, :remote, :cancel_reason, :answers, :journal

      def initialize(session, journal, log = nil)
        @session = session
        @journal = journal
        @log = log
        @answers = {}
        @recovery_started = false
        reset
      end

      def reset
        @local = nil
        @remote = nil
        @local_accept = nil
        @remote_accept = nil
        @committing = false
        @prepared_sent = false
        @decided = false
        @peer_prepared = false
        @go = false
        @peer_done = false
        @cancel_reason = nil
      end

      def role
        @session.role
      end

      def host?
        role == :host
      end

      def peer
        @session.peer || {}
      end

      def peer_name
        Trade.utf8(peer["name"])
      end

      def peer_id
        peer["trainer_id"].to_i
      end

      def connected?
        @session.connected?
      end

      def committing?
        @committing
      end

      def peer_prepared?
        @peer_prepared
      end

      def go?
        @go
      end

      def peer_done?
        @peer_done
      end

      def decided?
        @decided
      end

      def prepared_sent?
        @prepared_sent
      end

      # Hay oferta del otro (valida o con el motivo del rechazo).
      def remote_offer?
        !@remote.nil?
      end

      def accepted_by_peer?
        !@local.nil? && !@remote.nil? && @remote_accept == trade_id
      end

      def accepted_locally?
        !@local.nil? && !@remote.nil? && @local_accept == trade_id
      end

      # Id del intercambio: nonce del anfitrion - nonce del invitado.
      def trade_id
        return nil unless @local && @remote
        host? ? "#{@local[:nonce]}-#{@remote[:nonce]}" : "#{@remote[:nonce]}-#{@local[:nonce]}"
      end

      # Procesa lo que haya llegado. Se llama cada frame desde el flujo de
      # intercambio y desde el menu Online.
      def update
        return if @session.nil?
        @session.take(TYPES).each do |type, payload|
          begin
            handle(type, payload)
          rescue Error => error
            log("mensaje #{Protocol.name_for(type)} descartado: #{error.message}")
          end
        end
      end

      # --- acciones locales ---------------------------------------------------

      # Ofrece el Pokemon del hueco slot ya codificado (blob). Una oferta nueva
      # anula las aceptaciones anteriores de los dos lados.
      def offer(slot, pkmn, blob)
        raise Error, "ya se esta cerrando un intercambio" if @committing
        nonce = Trade.new_nonce
        @local = { :nonce => nonce, :slot => slot, :pokemon => pkmn, :blob => blob,
                   :hash => Trade.digest(blob) }
        @local_accept = nil
        @remote_accept = nil
        @cancel_reason = nil
        data = Protocol.pack_fields(OFFER_SCHEMA, "nonce" => nonce, "pokemon" => blob)
        ok = @session.send_bulk(OFFER, data)
        log("oferta enviada: #{PokemonCodec.species_label(pkmn)} (hueco #{slot}, #{blob.size} B)")
        !!ok
      end

      def accept
        raise Error, "no hay dos ofertas que aceptar" unless @local && @remote && !@remote[:error]
        @local_accept = trade_id
        @session.send_message(ACCEPT, "trade" => trade_id, "mine" => @local[:hash],
                              "theirs" => @remote[:hash])
        log("aceptado #{trade_id}")
        check_commit
        true
      end

      # Cancela la negociacion (no vale tras mandar PREPARADO o decidir).
      def cancel(reason)
        nonce = @local ? @local[:nonce] : ""
        @session.send_message(CANCEL, "nonce" => nonce, "reason" => reason.to_s) if connected?
        log("cancelado por este lado: #{reason}")
        reset
        true
      end

      def prepared!
        @prepared_sent = true
        send_commit(PREPARED)
      end

      def decided!
        @decided = true
      end

      def go!
        send_commit(GO)
      end

      def done!
        send_commit(DONE)
      end

      # Al conectar con alguien: pregunta por cada diario pendiente con el.
      def start_recovery(entries)
        return if @recovery_started || !connected?
        @recovery_started = true
        entries.each do |entry|
          @session.send_message(RECOVER, "trade" => entry["trade"],
                                "state" => entry["state"], "ask" => 1)
          log("pendiente #{entry['trade']} (#{entry['state']}): preguntando a #{peer_name}")
        end
      end

      def recovery_started?
        @recovery_started
      end

      def tell(trade, state)
        @session.send_message(RECOVER, "trade" => trade, "state" => state, "ask" => 0) if connected?
      end

      # --- mensajes del otro --------------------------------------------------

      private

      def handle(type, payload)
        case type
        when OFFER then on_offer(payload)
        when ACCEPT then on_accept(payload)
        when CANCEL then on_cancel(payload)
        when COMMIT then on_commit(payload)
        when RECOVER then on_recover(payload)
        end
      end

      def on_offer(data)
        if @committing
          log("oferta nueva ignorada: el intercambio ya se esta cerrando")
          return
        end
        fields = Protocol.unpack_fields(OFFER_SCHEMA, data)
        nonce = fields["nonce"].to_s
        raise Error, "nonce no valido" unless nonce =~ NONCE
        blob = fields["pokemon"]
        @remote = { :nonce => nonce, :blob => blob, :hash => Trade.digest(blob) }
        @local_accept = nil
        @remote_accept = nil
        @cancel_reason = nil
        begin
          pkmn = PokemonCodec.decode(blob)
          problem = Trade.receive_problem(pkmn)
          raise Error, problem if problem
          @remote[:pokemon] = pkmn
          log("oferta de #{peer_name}: #{PokemonCodec.species_label(pkmn)} " +
              "Nv. #{PokemonCodec::GameData.level(pkmn)} (#{blob.size} B)")
        rescue Error => error
          # Se cancela todo: el otro ve el motivo y puede ofrecer otro.
          log("oferta de #{peer_name} rechazada: #{error.message}")
          @session.send_message(CANCEL, "nonce" => @local ? @local[:nonce] : "",
                                "reason" => "tu Pokemon no vale en el juego de " +
                                            "#{Trade.utf8(@session.identity['name'])}: #{error.message}")
          reset
          @cancel_reason = "El Pokemon que ofrece #{peer_name} no vale: #{error.message}"
        end
      end

      def on_accept(values)
        return log("ACCEPT sin las dos ofertas: ignorado") unless @local && @remote
        return if @committing
        if values["trade"] == trade_id && values["mine"] == @remote[:hash] &&
           values["theirs"] == @local[:hash]
          @remote_accept = trade_id
          log("#{peer_name} acepta #{trade_id}")
          check_commit
        else
          log("ACCEPT de otra pareja de ofertas ignorado (#{values['trade']})")
        end
      end

      def on_cancel(values)
        nonce = values["nonce"].to_s
        if @remote && !nonce.empty? && nonce != @remote[:nonce]
          return log("CANCEL de una oferta anterior ignorado")
        end
        if @committing && host? && @decided
          return log("CANCEL tras decidir ignorado (#{values['reason']})")
        end
        reason = Trade.utf8(values["reason"]).to_s
        log("#{peer_name} cancela: #{reason}")
        was_prepared = @prepared_sent
        trade = trade_id
        reset
        @aborted_trade = was_prepared ? trade : nil
        @cancel_reason = reason.empty? ? "#{peer_name} cancelo el intercambio" :
                                         "#{peer_name} cancelo: #{reason}"
      end

      public

      # Si el anfitrion cancelo despues de que este lado (invitado) mandara
      # PREPARADO, el diario "preparado" de ese trade se anula.
      def aborted_trade
        @aborted_trade
      end

      def clear_aborted
        @aborted_trade = nil
      end

      private

      def on_commit(values)
        step = values["step"].to_i
        trade = values["trade"].to_s
        unless @committing && trade == trade_id
          return log("COMMIT #{step} de #{trade} fuera de lugar: ignorado")
        end
        case step
        when PREPARED
          return log("PREPARADO en el invitado: ignorado") unless host?
          @peer_prepared = true
          log("#{peer_name} esta preparado (#{trade})")
        when GO
          return log("ADELANTE en el anfitrion: ignorado") if host? || !@prepared_sent
          @go = true
          log("#{peer_name} confirma y ya ha guardado (#{trade})")
        when DONE
          return log("HECHO sin decidir: ignorado") unless host? && @decided
          @peer_done = true
          log("#{peer_name} termino y guardo (#{trade})")
        end
      end

      def on_recover(values)
        trade = values["trade"].to_s
        raise Error, "trade no valido en RECOVER" unless trade =~ TRADE_ID
        if values["ask"].to_i == 1
          state = @journal ? @journal.state_of(trade) : S_UNKNOWN
          tell(trade, state)
          log("#{peer_name} pregunta por #{trade}: #{state}")
        else
          state = values["state"].to_s
          raise Error, "estado no valido en RECOVER" unless STATES.include?(state)
          @answers[trade] = state
          log("#{peer_name} dice que #{trade} esta #{state}")
        end
      end

      def check_commit
        return unless accepted_locally? && accepted_by_peer?
        @committing = true
        log("los dos aceptan #{trade_id}: confirmacion en dos fases")
      end

      def send_commit(step)
        @session.send_message(COMMIT, "trade" => trade_id, "step" => step)
      end

      def log(message)
        @log.call("P2P Trade " + message) if @log
        nil
      rescue Exception
        nil
      end
    end

    # =========================================================================
    # Operaciones con el juego, sin UI y sin bloquear: commit, aplicar,
    # guardar y recuperar. El flujo (trade_ui.rb) y los tests las llaman.
    #
    # game (adaptador) responde a:
    #   trainer_id, trainer_name, save_slot, party (Array)
    #   find(identidad) -> lugar o nil   lugar = [:party, i] o [caja, i]
    #   get(lugar), put(lugar, pkmn), add(pkmn) -> lugar o nil
    #   register(pkmn) (Pokedex), save! -> true/false (con copia antes)
    # =========================================================================
    class Trader
      attr_reader :machine, :journal, :game

      def initialize(machine, journal, game, log = nil)
        @machine = machine
        @journal = journal
        @game = game
        @log = log
      end

      # --- reglas del lado que ofrece -------------------------------------------

      # Motivo por el que no se puede ofrecer el hueco slot, o nil.
      def offer_problem(slot)
        party = @game.party
        pkmn = party[slot]
        return "no hay Pokemon en ese hueco" if pkmn.nil?
        return "los huevos no se pueden intercambiar" if Trade.egg?(pkmn)
        return "los Pokemon oscuros no se pueden intercambiar" if Trade.shadow?(pkmn)
        problem = Trade.anil? ? P2P::Anil.offer_problem(pkmn) : nil
        return problem if problem
        held = promised[PokemonCodec.identity(pkmn)]
        if held
          return "esta en un intercambio pendiente con #{Trade.safe(held)}. Conectate con " +
                 "#{Trade.safe(held)} y abre el menu Online para terminarlo"
        end
        able = 0
        party.each_with_index do |other, i|
          next if i == slot || other.nil? || Trade.egg?(other)
          able += 1 if other.instance_variable_get("@hp").to_i > 0
        end
        return "es tu unico Pokemon sano: te quedarias sin ninguno para luchar" if able == 0
        nil
      end

      # Pokemon de esta partida dados en un intercambio que aun no se sabe si
      # se hizo: { identidad => nombre del otro }. El otro puede tenerlos ya,
      # asi que volver a ofrecerlos (a el o a cualquiera) los duplicaria.
      def promised
        found = {}
        @journal.pending.each do |e|
          next unless e["me_id"] == @game.trainer_id && e["save_slot"] == @game.save_slot
          found[e["given_id"]] = e["peer_name"] if [S_PREPARED, S_DECIDED].include?(e["state"])
        end
        found
      end

      # Queda algun pendiente con este jugador que pueda cambiar la partida.
      def unresolved?
        pending_with_peer.any? { |e| [S_PREPARED, S_DECIDED].include?(e["state"]) }
      end

      # Codifica (con comprobacion de ida y vuelta) y ofrece. nil o motivo.
      def offer(slot)
        problem = offer_problem(slot)
        return problem if problem
        pkmn = @game.party[slot]
        begin
          blob = PokemonCodec.check(pkmn)
        rescue Error => error
          log("no se puede ofrecer #{PokemonCodec.species_label(pkmn)}: #{error.message}")
          return "este Pokemon no se puede mandar: #{error.message}"
        end
        return "se perdio la conexion" unless @machine.offer(slot, pkmn, blob)
        nil
      end

      # --- commit -------------------------------------------------------------

      # Datos del diario del intercambio que se esta cerrando.
      def entry(state)
        m = @machine
        {
          "version" => 1, "trade" => m.trade_id, "role" => m.role.to_s, "state" => state,
          "peer_id" => m.peer_id, "peer_name" => m.peer_name,
          "me_id" => @game.trainer_id, "me_name" => @game.trainer_name,
          "save_slot" => @game.save_slot, "slot" => m.local[:slot],
          "given_id" => PokemonCodec.identity(m.local[:pokemon]), "given" => m.local[:blob],
          "received_id" => PokemonCodec.identity(m.remote[:pokemon]),
          "received" => m.remote[:blob], "time" => Time.now.to_i
        }
      end

      # Invitado, paso 2: diario "preparado" y PREPARADO al anfitrion.
      def guest_prepare!
        @journal.write(entry(S_PREPARED))
        @machine.prepared!
        true
      end

      # Anfitrion, paso 3: decidir, aplicar y guardar. Devuelve el Pokemon
      # recibido ya en el equipo, o nil si no se pudo (y entonces cancela).
      def host_decide!
        data = entry(S_DECIDED)
        @journal.write(data)
        place, received, previous = apply(data)
        if @game.save!
          @machine.decided!
          @journal.update(data["trade"], S_SAVED)
          @machine.go!
          log("intercambio #{data['trade']} decidido y guardado")
          return received
        end
        # Sin guardar no se decide: se deshace en memoria, se anula y se
        # avisa al invitado (aun no ha aplicado nada: espera ADELANTE).
        undo(place, previous)
        @journal.discard(data["trade"], "no se pudo guardar")
        @machine.cancel("no se pudo guardar la partida de #{@game.trainer_name}")
        log("intercambio #{data['trade']} anulado: no se pudo guardar")
        nil
      end

      # Invitado, paso 4: aplicar, guardar y HECHO. Devuelve
      # [Pokemon recibido, guardado?]. Sin guardar el diario se queda.
      def guest_finish!
        trade = @machine.trade_id
        data = @journal.find(trade) || entry(S_PREPARED)
        _, received, = apply(data)
        saved = @game.save!
        if saved
          @journal.finish(trade, "con #{data['peer_name']}")
          @machine.done!
          log("intercambio #{trade} terminado y guardado")
        else
          log("intercambio #{trade} aplicado pero NO guardado; el diario sigue pendiente")
        end
        [received, saved]
      end

      # Anfitrion, paso 5: el invitado ya guardo.
      def host_finish!
        @journal.finish(@machine.trade_id, "con #{@machine.peer_name}")
      end

      # Invitado: el anfitrion cancelo tras nuestro PREPARADO (no decidio).
      def guest_abort!(trade)
        @journal.discard(trade, "cancelado por el anfitrion") if @journal.find(trade)
      end

      # --- aplicar (idempotente) ------------------------------------------------

      # Cambia en la partida el Pokemon dado por el recibido. Si ya estaba
      # hecho (el recibido esta y el dado no) no toca nada. Si el dado ya no
      # esta (se libero o se movio), el recibido entra en el equipo o en el
      # PC. Devuelve [lugar, recibido, anterior].
      def apply(data)
        given_id = data["given_id"]
        received_id = data["received_id"]
        have_received = @game.find(received_id)
        have_given = @game.find(given_id)
        if have_received && !have_given
          log("#{data['trade']}: ya estaba aplicado")
          return [have_received, @game.get(have_received), nil]
        end
        received = PokemonCodec.decode(data["received"])
        # Como pbStartTrade: 2 = intercambiado (147 - PScreen_Trading.rb:203).
        if received.respond_to?(:obtain_method=)   # v21
          received.obtain_method = 2
          received.traded = true if received.respond_to?(:traded=)
        else
          received.instance_variable_set("@obtainMode", 2)
        end
        place = nil
        slot_place = [:party, data["slot"].to_i]
        if have_given
          # Primero el hueco ofrecido si sigue siendo el mismo Pokemon.
          place = (@game.get(slot_place) &&
                   PokemonCodec.identity(@game.get(slot_place)) == given_id) ? slot_place : have_given
          previous = @game.get(place)
          @game.put(place, received)
        else
          previous = nil
          place = @game.add(received)
          raise Error, "no hay sitio ni en el equipo ni en el PC" unless place
        end
        @game.register(received)
        log("#{data['trade']}: #{PokemonCodec.species_label(received)} entra en #{place.inspect}" +
            (previous ? " en lugar de #{PokemonCodec.species_label(previous)}" : ""))
        [place, received, previous]
      end

      def undo(place, previous)
        return unless place && previous
        @game.put(place, previous)
      end

      # --- recuperacion ---------------------------------------------------------

      # Diarios pendientes que son de ESTA partida y de este otro jugador.
      def pending_with_peer
        @journal.pending.select do |e|
          e["peer_id"] == @machine.peer_id && e["peer_name"] == @machine.peer_name &&
            e["me_id"] == @game.trainer_id && e["save_slot"] == @game.save_slot
        end
      end

      # Un paso de reconciliacion. Pregunta al conectar y actua con cada
      # respuesta. Devuelve textos para el jugador. Hace cambios en la
      # partida: llamarlo solo desde un punto seguro (menu Online).
      def recover_step!
        notes = []
        return notes unless @machine.connected?
        @machine.update
        unless @machine.recovery_started?
          @machine.start_recovery(pending_with_peer)
        end
        pending_with_peer.each do |data|
          trade = data["trade"]
          answer = @machine.answers.delete(trade)
          next if answer.nil?
          note = resolve(data, answer)
          notes << note if note
        end
        notes
      end

      def resolve(data, answer)
        trade = data["trade"]
        peer = data["peer_name"]
        case data["state"]
        when S_PREPARED
          if [S_DECIDED, S_SAVED, S_DONE].include?(answer)
            apply(data)
            if @game.save!
              @journal.finish(trade, "recuperado con #{peer}")
              @machine.tell(trade, S_DONE)
              return "Se completo el intercambio pendiente con #{peer} y se guardo la partida."
            end
            return "Se completo el intercambio pendiente con #{peer}, pero NO se pudo " +
                   "guardar. Guarda la partida."
          elsif [S_UNKNOWN, S_VOID].include?(answer)
            @journal.discard(trade, "#{peer} no lo llego a confirmar")
            @machine.tell(trade, S_VOID)
            return "El intercambio pendiente con #{peer} no se llego a hacer: " +
                   "conservas tu Pokemon."
          end
        when S_DECIDED, S_SAVED
          # La decision del anfitrion vale: asegurar que esta aplicado y
          # guardado aqui (idempotente) antes de dar nada por cerrado.
          if data["state"] == S_DECIDED
            apply(data)
            return "No se pudo guardar el intercambio pendiente con #{peer}. Guarda la partida." unless @game.save!
            @journal.update(trade, S_SAVED)
          end
          if [S_DONE, S_UNKNOWN, S_VOID].include?(answer)
            @journal.finish(trade, "recuperado con #{peer}")
            return "Intercambio pendiente con #{peer} terminado."
          end
          # El otro sigue "preparado": ya ha preguntado o preguntara, y con
          # nuestra respuesta (guardado) lo aplicara y dira "hecho".
          return nil
        end
        nil
      end

      def log(message)
        @log.call("P2P Trade " + message) if @log
      rescue Exception
      end
    end

    # Texto para los mensajes del juego: sin "\" (codigos de control de
    # pbMessage, 053 - Messages.rb) ni saltos de linea.
    def self.safe(text)
      utf8(text).gsub("\\", "/").gsub(/[\r\n]+/, " ")
    end

    # Datos clave de un Pokemon para decidir: 3-4 lineas para pbMessage.
    # Los nombres salen de las mismas funciones que la pantalla de datos
    # (135 - PScreen_Summary.rb:212/342/491); si alguna falla se omite.
    def self.describe(pkmn)
      name = lookup("PBSpecies", pkmn.instance_variable_get("@species")) ||
             "##{pkmn.instance_variable_get('@species')}"
      level = PokemonCodec::GameData.level(pkmn)
      nick = safe(pkmn.instance_variable_get("@name"))
      first = "#{name} Nv. #{level}"
      first += " \"#{nick}\"" if !nick.empty? && nick != name
      first += " (shiny)" if (pkmn.respond_to?(:isShiny?) && pkmn.isShiny?) rescue false
      lines = [first]
      ot = safe(pkmn.instance_variable_get("@ot"))
      id = pkmn.instance_variable_get("@trainerID").to_i & 0xFFFF
      second = "EO #{ot} (ID #{sprintf('%05d', id)})"
      item = pkmn.instance_variable_get("@item").to_i
      second += ", lleva #{lookup('PBItems', item) || item}" if item > 0
      lines << second
      extra = []
      nature = (pkmn.respond_to?(:nature) ? lookup("PBNatures", pkmn.nature) : nil) rescue nil
      extra << "naturaleza #{nature}" if nature
      ability = (pkmn.respond_to?(:ability) ? lookup("PBAbilities", pkmn.ability) : nil) rescue nil
      extra << "habilidad #{ability}" if ability
      lines << extra.join(", ") unless extra.empty?
      moves = (pkmn.instance_variable_get("@moves") || []).map do |move|
        id = move.instance_variable_get("@id").to_i
        id > 0 ? (lookup("PBMoves", id) || "##{id}") : nil
      end.compact
      lines << "Mov.: " + moves.join(", ") unless moves.empty?
      lines.join("\n")
    end

    def self.lookup(mod, id)
      return nil unless Object.const_defined?(mod)
      value = Object.const_get(mod).getName(id)
      value.nil? || value.to_s.empty? ? nil : safe(value)
    rescue Exception
      nil
    end

    # Carpeta del diario: P2P\intercambios junto a p2p.log.
    def self.journal_dir
      base = defined?(P2P::Loader) && P2P::Loader.respond_to?(:dir) ? P2P::Loader.dir : "P2P"
      File.join(base, "intercambios")
    end
  end
end
