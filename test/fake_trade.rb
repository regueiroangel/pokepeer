# -*- coding: utf-8 -*-
# Dobles para probar el intercambio (src/p2p/trade.rb y trade_ui.rb):
#   FakeTradeGame  partida falsa con equipo, PC, Pokedex y guardado. crash!
#                  vuelve a lo ultimo guardado (el juego se cerro sin guardar).
#   FakeTradeUi    pantallas falsas con guion (eleccion, revision, esperas).
#   AutoPeer       el otro jugador, cooperativo, con el API no bloqueante.
#   TradePair      dos sesiones enlazadas + maquinas + traders + diarios.
require File.join(File.dirname(__FILE__), "fake_game")
require "tmpdir"
require "fileutils"

class FakeTradeGame
  attr_accessor :party, :boxes, :fail_save, :name, :id, :slot_number
  attr_reader :saves, :registered

  def initialize(name, id, party)
    @name = name
    @id = id
    @slot_number = 0
    @party = party
    @boxes = [Array.new(30), Array.new(30)]
    @saves = 0
    @registered = []
    @fail_save = false
    @saved = snapshot
  end

  def trainer_id; @id; end
  def trainer_name; @name; end
  def save_slot; @slot_number; end

  def find(identity)
    @party.each_with_index do |p, i|
      return [:party, i] if p && P2P::PokemonCodec.identity(p) == identity
    end
    @boxes.each_with_index do |box, b|
      box.each_with_index do |p, i|
        return [b, i] if p && P2P::PokemonCodec.identity(p) == identity
      end
    end
    nil
  end

  def get(place)
    place[0] == :party ? @party[place[1]] : @boxes[place[0]][place[1]]
  end

  def put(place, pkmn)
    if place[0] == :party
      @party[place[1]] = pkmn
    else
      @boxes[place[0]][place[1]] = pkmn
    end
  end

  def add(pkmn)
    if @party.size < 6
      @party << pkmn
      return [:party, @party.size - 1]
    end
    @boxes.each_with_index do |box, b|
      box.each_with_index do |p, i|
        next if p
        box[i] = pkmn
        return [b, i]
      end
    end
    nil
  end

  def register(pkmn)
    @registered << pkmn.species
  end

  def save!
    return false if @fail_save
    @saves += 1
    @saved = snapshot
    true
  end

  # Lo guardado: blobs del equipo y de las cajas.
  def snapshot
    {
      :party => @party.map { |p| P2P::PokemonCodec.encode(p) },
      :boxes => @boxes.map { |box| box.map { |p| p ? P2P::PokemonCodec.encode(p) : nil } }
    }
  end

  # Se cierra el juego sin guardar: todo vuelve a la ultima partida guardada.
  def crash!
    @party = @saved[:party].map { |blob| P2P::PokemonCodec.decode(blob) }
    @boxes = @saved[:boxes].map { |box| box.map { |blob| blob ? P2P::PokemonCodec.decode(blob) : nil } }
  end

  # Identidades de lo GUARDADO (lo que de verdad tiene el jugador).
  def saved_identities
    all = @saved[:party] + @saved[:boxes].flatten.compact
    all.map { |blob| P2P::PokemonCodec.identity(P2P::PokemonCodec.decode(blob)) }
  end

  def identities
    (@party + @boxes.flatten.compact).map { |p| P2P::PokemonCodec.identity(p) }
  end
end

class FakeTradeUi
  attr_reader :messages, :waits, :animations, :reviews_shown
  attr_accessor :choices, :reviews, :on_wait, :pump, :evolve_to

  def initialize(opts = {})
    @choices = opts[:choices] || [0]
    @reviews = opts[:reviews] || []
    @on_wait = opts[:on_wait]
    @pump = opts[:pump] || proc { }
    @evolve_to = opts[:evolve_to]
    @messages = []
    @waits = []
    @animations = []
    @reviews_shown = []
  end

  def message(text)
    @messages << text
  end

  def choose_pokemon(party, problem)
    @last_problem = problem
    @choices.shift
  end

  def problem_for(slot)
    @last_problem.call(slot)
  end

  def wait(text, opts = {})
    @waits << text
    300.times do |i|
      @pump.call
      return :ok if yield
      result = @on_wait && @on_wait.call(text, i)
      return result if result
    end
    :timeout
  end

  def review(remote, local, peer_name)
    @reviews_shown << [P2P::Trade.describe(remote), local.name, peer_name]
    @reviews.shift || :accept
  end

  # La escena del juego evoluciona al recibido si toca (pbEndScreen).
  def animation(given, received, peer_name)
    @animations << [given.species, received.species, peer_name]
    received.species = @evolve_to if @evolve_to
  end
end

# El otro jugador: ofrece, acepta y cierra solo, salvo lo que se le diga.
class AutoPeer
  attr_accessor :accept, :slot, :offer_first, :stop_at
  attr_reader :machine, :trader

  def initialize(machine, trader, opts = {})
    @machine = machine
    @trader = trader
    @slot = opts[:slot] || 0
    @accept = opts.has_key?(:accept) ? opts[:accept] : true
    @offer_first = opts[:offer_first]
    @stop_at = opts[:stop_at]
    @offered = false
  end

  def step
    @machine.update
    return if @stop_at == :all
    if !@offered && (@offer_first || @machine.remote_offer?)
      @offered = true
      @trader.offer(@slot)
    end
    if @accept && @machine.remote_offer? && @machine.local && !@machine.accepted_locally? &&
       !@machine.committing?
      @machine.accept
    end
    return unless @machine.committing?
    if @machine.host?
      if @machine.peer_prepared? && !@decided && @stop_at != :decide
        @decided = true
        @trader.host_decide!
      end
      if @machine.peer_done? && !@finished
        @finished = true
        @trader.host_finish!
      end
    else
      if !@prepared && @stop_at != :prepare
        @prepared = true
        @trader.guest_prepare!
      end
      if @machine.go? && !@finished && @stop_at != :finish
        @finished = true
        @trader.guest_finish!
      end
    end
  end
end

# Runtime minimo para Flow: session y log.
class TradeRuntime
  attr_accessor :session, :log

  def initialize(session, log)
    @session = session
    @log = log
  end
end

# Dos jugadores conectados: Ana (anfitriona) y Luis (invitado).
class TradePair
  attr_reader :host_game, :guest_game, :hs, :gs, :hm, :gm, :ht, :gt, :hj, :gj,
              :logs, :a, :b

  def initialize(host_game, guest_game, dirs, logs = [])
    @host_game = host_game
    @guest_game = guest_game
    @logs = logs
    @hj = P2P::Trade::Journal.new(dirs[0], log_for("A"))
    @gj = P2P::Trade::Journal.new(dirs[1], log_for("B"))
    connect
  end

  def log_for(who)
    proc { |line| @logs << "#{who} #{line}" }
  end

  # Conexion nueva (otra sesion, maquinas y traders nuevos; mismos diarios
  # y partidas).
  def connect
    @a = P2P::Transport::FakeTransport.new
    @b = P2P::Transport::FakeTransport.new
    @a.peer = @b
    @b.peer = @a
    clock = FakeClock.new
    @hs = P2P::Session.new(@a, { "name" => @host_game.name, "trainer_id" => @host_game.id },
                           :role => :host, :clock => clock)
    @gs = P2P::Session.new(@b, { "name" => @guest_game.name, "trainer_id" => @guest_game.id },
                           :role => :guest, :clock => clock)
    @hs.start
    @gs.start
    4.times { @gs.update; @hs.update }
    raise "no conectan" unless @hs.connected? && @gs.connected?
    @hm = P2P::Trade::Machine.new(@hs, @hj, log_for("A"))
    @gm = P2P::Trade::Machine.new(@gs, @gj, log_for("B"))
    @ht = P2P::Trade::Trader.new(@hm, @hj, @host_game, log_for("A"))
    @gt = P2P::Trade::Trader.new(@gm, @gj, @guest_game, log_for("B"))
    self
  end

  def pump(times = 3)
    times.times do
      @gs.update
      @hs.update
      @hm.update
      @gm.update
    end
  end

  # Lo que se mande a partir de ahora se pierde; despues se cierra todo.
  def cut!
    @a.peer = nil
    @b.peer = nil
  end

  def drop!
    cut!
    @a.close
    @b.close
    @hs.update
    @gs.update
  end

  # Reconciliacion despues de reconectar, hasta que no quede nada.
  def recover!(rounds = 8)
    notes = []
    rounds.times do
      pump(2)
      notes.concat(@ht.recover_step!)
      notes.concat(@gt.recover_step!)
    end
    notes
  end
end

def trade_tmpdir(tag)
  dir = File.join(Dir.tmpdir, "p2p_trade_#{tag}_#{$$}_#{rand(1_000_000)}")
  FileUtils.mkdir_p(dir)
  dir
end
