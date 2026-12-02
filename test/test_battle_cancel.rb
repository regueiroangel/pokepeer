# Cancelar la eleccion mientras el otro no ha elegido (docs/combate.md,
# «Cancelar la eleccion»). El anfitrion arbitra: su eleccion sale cuando
# tiene la del invitado y eso compromete el turno.
require File.join(File.dirname(__FILE__), "test_battle")

# La escena falsa puede pulsar B en una espera concreta y quedarse en el
# menu hasta que se cumpla algo (para fijar el orden entre los dos hilos).
class FakeBattleScene
  attr_accessor :cancel_on_wait
  attr_reader :cancels

  def p2p_cancel_pressed?
    return false unless @cancel_on_wait && @waits >= @cancel_on_wait
    @cancel_on_wait = nil
    @cancels = @cancels.to_i + 1
    true
  end

  unless method_defined?(:p2p_cancel_test_pbCommandMenu)
    alias_method :p2p_cancel_test_pbCommandMenu, :pbCommandMenu
    def pbCommandMenu(i)
      while @script.first && @script.first[0] == :wait_until
        cond = @script.shift[1]
        20000.times do
          break if cond.call
          @pump.call if @pump
          Thread.pass
        end
        raise "wait_until: la condicion no se cumplio" unless cond.call
      end
      p2p_cancel_test_pbCommandMenu(i)
    end
  end
end

class TestBattleCancel < TinyTest::Case
  include BattleRig

  def preparar
    make_links
    make_ready
    @pump_a = proc { @host.update; @link_a.update; @clock.advance(0.01); Thread.pass }
    @pump_b = proc { @guest.update; @link_b.update; @clock.advance(0.01); Thread.pass }
  end

  def correr(battles)
    results = {}
    errors = []
    threads = battles.map do |name, battle|
      Thread.new do
        begin
          results[name] = battle.pbStartBattle(true)
        rescue Exception => e
          errors << "#{name}: #{e.class}: #{e.message} #{(e.backtrace || []).first(4).join(' | ')}"
        end
      end
    end
    threads.each do |t|
      unless t.join(60)
        threads.each { |x| x.kill }
        raise "se colgo; log: #{@logs.last(8).inspect}"
      end
    end
    raise errors.join(" ; ") unless errors.empty?
    results
  end

  def pp_de(battle, side, slot)
    party = side == 0 ? battle.party1 : battle.party2
    party[0].moves[slot].pp
  end

  def mismos_hashes
    ha = @link_a.local_hashes
    hb = @link_b.local_hashes
    (ha.keys & hb.keys).each { |t| assert_equal(ha[t][0], hb[t][0], "hash distinto en el turno #{t}") }
  end

  # El invitado elige, pulsa B antes de que el anfitrion elija y cambia de
  # movimiento: vale el segundo en los dos juegos.
  def test_invitado_cancela_y_cambia_de_movimiento
    preparar
    guest_scene = nil
    # El anfitrion elige cuando ya le llego la peticion de cancelar.
    script_a = AutoScript.new([[:wait_until, proc { @link_a.instance_variable_get(:@cancel_requests).size > 0 }],
                               [:fight, 0], [:run, true]])
    script_b = AutoScript.new([[:fight, 0], [:fight, 1]] + [[:fight, 0]] * 5)
    battle_a = make_battle(@link_a, script_a, @pump_a)
    battle_b = make_battle(@link_b, script_b, @pump_b)
    guest_scene = battle_b.scene
    guest_scene.cancel_on_wait = 1
    correr(:a => battle_a, :b => battle_b)
    [battle_a, battle_b].each do |battle|
      assert_equal(10, pp_de(battle, 1, 0), "el movimiento cancelado no debe usarse")
      assert_equal(9, pp_de(battle, 1, 1), "debe usarse el movimiento nuevo")
    end
    mismos_hashes
    assert(@logs.any? { |l| l.include?("pide cancelar") }, "el invitado debe pedir cancelar")
    assert(@logs.any? { |l| l.include?("acepta cancelar") }, "el anfitrion debe aceptarlo")
    assert(guest_scene.wait_texts.any? { |t| t.include?("B: cambiar tu eleccion") },
           "la espera debe decir que se puede cambiar: #{guest_scene.wait_texts.inspect}")
  end

  # El anfitrion elige, pulsa B mientras el invitado aun no ha elegido y
  # cambia: vale el segundo. No viaja nada al cancelar.
  def test_anfitrion_cancela_y_cambia_de_movimiento
    preparar
    host_scene = nil
    script_a = AutoScript.new([[:fight, 0], [:fight, 3], [:run, true]])
    script_b = AutoScript.new([[:wait_until, proc { host_scene.cancels.to_i >= 1 }]] +
                              [[:fight, 0]] * 5)
    battle_a = make_battle(@link_a, script_a, @pump_a)
    battle_b = make_battle(@link_b, script_b, @pump_b)
    host_scene = battle_a.scene
    host_scene.cancel_on_wait = 1
    correr(:a => battle_a, :b => battle_b)
    [battle_a, battle_b].each do |battle|
      assert_equal(10, pp_de(battle, 0, 0), "el movimiento cancelado no debe usarse")
      assert_equal(9, pp_de(battle, 0, 3), "debe usarse el movimiento nuevo")
    end
    mismos_hashes
    assert(!@logs.any? { |l| l.include?("pide cancelar") }, "cancelar del anfitrion es local")
  end

  # Cancelar del invitado cruzado con el compromiso del anfitrion: gana el
  # compromiso y vale la eleccion que ya habia mandado. El lado anfitrion se
  # lleva a mano para fijar el orden exacto de los mensajes.
  def test_cancelar_que_llega_tarde_mantiene_la_eleccion
    preparar
    script_b = AutoScript.new([[:fight, 0], [:run, true]])
    battle_b = make_battle(@link_b, script_b, @pump_b)
    battle_b.scene.cancel_on_wait = 1
    guest = Thread.new do
      begin
        battle_b.pbStartBattle(true)
      rescue Exception => e
        "#{e.class}: #{e.message}"
      end
    end
    # 1. Llega la eleccion del invitado (rev 1) y despues su peticion de cancelar.
    5000.times do
      break if @link_a.peek_choice(1, 1) && @link_a.instance_variable_get(:@cancel_requests).size > 0
      @host.update
      @link_a.update
      Thread.pass
    end
    assert(@link_a.peek_choice(1, 1), "no llego la eleccion del invitado")
    assert_equal(1, @link_a.peek_choice(1, 1)[:rev])
    # 2. El anfitrion ya se habia comprometido: manda la suya con peer = 1 y
    #    no acepta la cancelacion.
    @link_a.take_choice(1, 1)
    @link_a.send_choice(1, 0, P2P::BattleLink::MOVE, 0, -1, 0, 1, 1)
    3000.times do
      break unless guest.alive?
      @host.update
      @link_a.update
      Thread.pass
    end
    assert(guest.join(30), "el invitado se colgo")
    assert_equal(9, pp_de(battle_b, 1, 0), "debe valer la eleccion que ya habia mandado")
    assert(@logs.any? { |l| l.include?("cancelar llego tarde") }, "el log debe contarlo")
    assert(!@logs.any? { |l| l.include?("DESYNC") }, "no es una desincronizacion")
  end

  # Una eleccion vieja (revision ya cancelada) que llegue tarde se ignora.
  def test_eleccion_de_una_revision_cancelada_se_ignora
    make_links
    make_ready
    @link_b.send_choice(4, 1, P2P::BattleLink::MOVE, 0, -1, 0, 1, 0)
    pump_all
    assert(@link_a.peek_choice(4, 1))
    @link_a.accept_cancel(4, 1, 1)
    assert_nil(@link_a.peek_choice(4, 1), "la eleccion cancelada se descarta")
    pump_all
    assert(@link_b.cancel_accepted?(4, 1, 1), "el invitado debe ver la confirmacion")
    assert(!@link_b.cancel_accepted?(4, 1, 2))
    @link_b.send_choice(4, 1, P2P::BattleLink::MOVE, 0, -1, 0, 1, 0)   # repetida, tarde
    pump_all
    assert_nil(@link_a.peek_choice(4, 1), "una revision cancelada no vuelve")
    @link_b.send_choice(4, 1, P2P::BattleLink::MOVE, 2, -1, 0, 2, 0)
    pump_all
    assert_equal(2, @link_a.peek_choice(4, 1)[:a], "la revision nueva si vale")
  end

  def test_mensaje_de_cancelar_en_el_protocolo
    assert_equal(37, P2P::Protocol::BATTLE_CANCEL)
    assert(P2P::Protocol::BATTLE_TYPES.include?(37), "el combate debe leer BATTLE_CANCEL del buzon")
    assert_equal("BATTLE_CANCEL", P2P::Protocol.name_for(37))
  end
end
