# PokePeer Online - equipo aleatorio local para Pokemon Anil (v21).
# Ruby 1.8.7 compatible.
#
# En Z el modo aleatorio genera LOS DOS equipos con una semilla compartida
# (random_team.rb). En Anil el generador de v16 no existe; se usa el generador
# de equipos del propio juego (RandomTeamGenerator del plugin Cable Club) para
# el equipo local. El equipo viaja al otro lado por el intercambio normal de
# BATTLE_TEAM, asi que la simulacion sigue siendo lockstep y el hash coincide.
# No es el modo "los dos juegos deciden los dos equipos" de Z; es un equipo
# aleatorio por jugador.
module P2P
  module AnilRandom
    class << self
      attr_reader :team

      def available?
        defined?(::RandomTeamGenerator) &&
          ::RandomTeamGenerator.respond_to?(:generate_team)
      end

      # Genera 6 Pokemon a nivel 50 con los sets del generador del juego.
      # Devuelve true si hay equipo; false si el plugin no esta o falla.
      def prepare
        return false unless available?
        # Sin las reglas de la partida: con pocas medallas, el tope de nivel
        # dejaria 14 en vez de 50, y el Modo Random cambiaria las especies.
        P2P::Anil.neutral do
          list = ::RandomTeamGenerator.generate_team
          return false unless list && !list.empty?
          list = list[0, 6]
          P2P::BattleLink.scale_party(list, 50)
          list.each { |pkmn| pkmn.heal if pkmn.respond_to?(:heal) }
          @team = list
        end
        true
      rescue Exception
        @team = nil
        false
      end

      def clear
        @team = nil
      end
    end
  end
end
