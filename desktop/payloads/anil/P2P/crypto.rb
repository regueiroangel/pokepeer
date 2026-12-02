# PokePeer Online - criptografia en Ruby puro (Ruby 1.8.7 compatible).
# Game.exe no trae OpenSSL ni Digest: ChaCha20-Poly1305 (RFC 8439), el AEAD
# de WireGuard, implementado a mano y validado con los vectores del RFC en
# test/test_link.rb. Sin hilos, sin gems.
#
# Rendimiento: Game.exe es Ruby 1.8.7 de 32 bits, donde los enteros solo son
# Fixnum hasta 2**30-1; por encima cada operacion crea un Bignum (lento).
#   * ChaCha20 trabaja con palabras de 32 bits partidas en dos mitades de 16
#     bits: sumas, XOR y rotaciones nunca pasan de 2**28 (siempre Fixnum).
#     La ronda se genera desenrollada con variables locales (sin llamadas a
#     metodos por cada cuarto de ronda); la rotacion de 16 bits es gratis
#     (se intercambian los nombres de las mitades al generar el codigo).
#   * Poly1305 sigue con Bignum (130 bits no caben en Fixnum de ninguna
#     forma barata), pero con muchas menos operaciones: bloques leidos con
#     unpack("V4") y reduccion modulo 2**130-5 por plegado en vez de "%".
# Medido con tools/bench_crypto.rb en 1.8.7 de 32 bits: seal de 120 bytes
# de 5,2 ms a ~2,2 ms (ver docs/enlace-directo.md). Resultado identico.
module P2P
  module Crypto
    MASK = 0xffffffff
    TAG_SIZE = 16
    SIGMA = [0x61707865, 0x3320646e, 0x79622d32, 0x6b206574]
    P1305 = (1 << 130) - 5
    M130 = (1 << 130) - 1
    M128 = (1 << 128) - 1

    # Generador del bloque ChaCha20 en mitades de 16 bits. Devuelve el codigo
    # de block_halves(k, counter, n): k son las 16 mitades de la clave
    # (key.unpack("v16")), n las 6 del nonce, y el resultado 32 mitades en
    # el orden de "v32" (baja, alta de cada palabra). Ejemplo del codigo
    # generado para "a += b; d ^= a; d <<<= 12":
    #   x0l += x4l; x0h = (x0h + x4h + (x0l >> 16)) & 0xffff; x0l &= 0xffff
    #   x12l ^= x0l; x12h ^= x0h
    #   t = x12h; x12h = ((x12h << 12) | (x12l >> 4)) & 0xffff; ...
    module ChaChaSource
      ROUNDS = [[0, 4, 8, 12], [1, 5, 9, 13], [2, 6, 10, 14], [3, 7, 11, 15],
                [0, 5, 10, 15], [1, 6, 11, 12], [2, 7, 8, 13], [3, 4, 9, 14]]

      def self.add(names, a, b)
        al, ah = names[a]
        bl, bh = names[b]
        "#{al} += #{bl}; #{ah} = (#{ah} + #{bh} + (#{al} >> 16)) & 0xffff; " +
          "#{al} &= 0xffff\n"
      end

      def self.xor_rotate(names, d, a, c)
        dl, dh = names[d]
        al, ah = names[a]
        code = "#{dl} ^= #{al}; #{dh} ^= #{ah}\n"
        if c == 16
          names[d] = [dh, dl]
        else
          code << "t = #{dh}; #{dh} = ((#{dh} << #{c}) | (#{dl} >> #{16 - c})) & 0xffff; " +
                  "#{dl} = ((#{dl} << #{c}) | (t >> #{16 - c})) & 0xffff\n"
        end
        code
      end

      def self.build
        names = []
        16.times { |i| names << ["x#{i}l", "x#{i}h"] }
        start = []
        4.times { |i| start << [(SIGMA[i] & 0xffff).to_s, (SIGMA[i] >> 16).to_s] }
        8.times { |i| start << ["k[#{2 * i}]", "k[#{2 * i + 1}]"] }
        start << ["(counter & 0xffff)", "((counter >> 16) & 0xffff)"]
        3.times { |i| start << ["n[#{2 * i}]", "n[#{2 * i + 1}]"] }
        code = "def self.block_halves(k, counter, n)\n"
        16.times { |i| code << "x#{i}l = #{start[i][0]}; x#{i}h = #{start[i][1]}\n" }
        code << "i = 0\nwhile i < 10\n"
        ROUNDS.each do |a, b, c, d|
          code << add(names, a, b) << xor_rotate(names, d, a, 16)
          code << add(names, c, d) << xor_rotate(names, b, c, 12)
          code << add(names, a, b) << xor_rotate(names, d, a, 8)
          code << add(names, c, d) << xor_rotate(names, b, c, 7)
        end
        # Cada palabra de la fila d se intercambia dos veces por doble ronda.
        16.times { |i| raise "ChaChaSource: mitades cruzadas" if names[i] != ["x#{i}l", "x#{i}h"] }
        code << "i += 1\nend\no = Array.new(32)\n"
        16.times do |i|
          code << "t = x#{i}l + #{start[i][0]}; o[#{2 * i}] = t & 0xffff; " +
                  "o[#{2 * i + 1}] = (x#{i}h + #{start[i][1]} + (t >> 16)) & 0xffff\n"
        end
        code << "o\nend\n"
        code
      end
    end

    module_eval(ChaChaSource.build)

    # Bloque ChaCha20 de 64 bytes. key: 32 bytes, nonce: 12 bytes.
    def self.block(key, counter, nonce)
      # "& MASK" con un Fixnum crea un Bignum temporal en 32 bits: solo si hace falta.
      counter &= MASK if counter < 0 || counter > 0x3fffffff
      block_halves(key.unpack("v16"), counter, nonce.unpack("v6")).pack("v32")
    end

    # XOR con el flujo de ChaCha20 de 16 en 16 bits (sin Bignum).
    def self.chacha20(key, counter, nonce, data)
      size = data.size
      return binary("") if size == 0
      k = key.unpack("v16")
      n = nonce.unpack("v6")
      words = (size % 2 == 0 ? data : data + "\0").unpack("v*")
      total = words.size
      out = Array.new(total)
      base = 0
      while base < total
        counter &= MASK if counter < 0 || counter > 0x3fffffff
        stream = block_halves(k, counter, n)
        limit = total - base
        limit = 32 if limit > 32
        j = 0
        while j < limit
          out[base + j] = words[base + j] ^ stream[j]
          j += 1
        end
        counter += 1
        base += 32
      end
      binary(out.pack("v*")[0, size])
    end

    # Poly1305 (RFC 8439 2.5). Bloques de 16 bytes leidos como 4 palabras y
    # reduccion por plegado: 2**130 = 5 (mod p), asi que
    # acc = (acc & (2**130-1)) + 5 * (acc >> 130) deja acc < 2**131 sin dividir.
    def self.poly1305(key, msg)
      k = key.unpack("V8")
      r = (k[0] & 0x0fffffff) | ((k[1] & 0x0ffffffc) << 32) |
          ((k[2] & 0x0ffffffc) << 64) | ((k[3] & 0x0ffffffc) << 96)
      s = k[4] | (k[5] << 32) | (k[6] << 64) | (k[7] << 96)
      size = msg.size
      rest = size % 16
      pad = rest == 0 ? 0 : 16 - rest
      words = (pad == 0 ? msg : msg + ("\0" * pad)).unpack("V*")
      blocks = words.size / 4
      full = 1 << 128
      acc = 0
      i = 0
      b = 0
      while b < blocks
        n = words[i] | (words[i + 1] << 32) | (words[i + 2] << 64) | (words[i + 3] << 96)
        # El byte 0x01 va justo detras del mensaje (bloque final incompleto).
        n |= (b == blocks - 1 && pad != 0) ? (1 << (8 * rest)) : full
        acc = (acc + n) * r
        acc = (acc & M130) + (acc >> 130) * 5
        i += 4
        b += 1
      end
      acc = (acc & M130) + (acc >> 130) * 5
      acc -= P1305 if acc >= P1305
      acc = (acc + s) & M128
      [acc & MASK, (acc >> 32) & MASK, (acc >> 64) & MASK, (acc >> 96) & MASK].pack("V4")
    end

    def self.pad16(data)
      rest = data.size % 16
      rest == 0 ? "" : "\0" * (16 - rest)
    end

    def self.mac_data(aad, cipher)
      aad + pad16(aad) + cipher + pad16(cipher) +
        [aad.size, 0, cipher.size, 0].pack("V4")
    end

    # Devuelve cifrado + etiqueta de 16 bytes.
    def self.seal(key, nonce, plain, aad = "")
      plain = binary(plain)
      aad = binary(aad)
      one_time = block(key, 0, nonce)[0, 32]
      cipher = chacha20(key, 1, nonce, plain)
      cipher + poly1305(one_time, mac_data(aad, cipher))
    end

    # Devuelve el texto plano o nil si la etiqueta no cuadra. La etiqueta se
    # comprueba ANTES de descifrar: un paquete falso no llega a procesarse.
    def self.open(key, nonce, sealed, aad = "")
      sealed = binary(sealed)
      aad = binary(aad)
      return nil if sealed.size < TAG_SIZE
      cipher = sealed[0, sealed.size - TAG_SIZE]
      tag = sealed[sealed.size - TAG_SIZE, TAG_SIZE]
      one_time = block(key, 0, nonce)[0, 32]
      return nil unless same?(poly1305(one_time, mac_data(aad, cipher)), tag)
      chacha20(key, 1, nonce, cipher)
    end

    def self.same?(a, b)
      return false if a.size != b.size
      diff = 0
      x = a.unpack("C*")
      y = b.unpack("C*")
      x.size.times { |i| diff |= x[i] ^ y[i] }
      diff == 0
    end

    # Dos claves (una por sentido) a partir de los secretos de los dos
    # codigos. ChaCha20 como funcion pseudoaleatoria (como HChaCha20).
    def self.derive_keys(host_secret, guest_secret)
      material = binary("PokePeerLink-v1:") + binary(host_secret) + binary(guest_secret)
      material = (material + ("\0" * 32))[0, 32]
      out = block(material, 0, "PZ-KDF-v1\000\000\000") +
            block(material, 1, "PZ-KDF-v1\000\000\000")
      [out[0, 32], out[32, 32]]
    end

    # Bytes aleatorios: RtlGenRandom de Windows (advapi32!SystemFunction036)
    # mezclado con rand por si la llamada no esta disponible.
    def self.random_bytes(n)
      fallback = []
      n.times { fallback << rand(256) }
      bytes = fallback
      begin
        if defined?(Win32API)
          buf = "\0" * n
          Win32API.new("advapi32", "SystemFunction036", "pl", "l").call(buf, n)
          sys = buf.unpack("C*")
          mixed = []
          n.times { |i| mixed << ((sys[i] || 0) ^ fallback[i]) }
          bytes = mixed
        end
      rescue Exception
        bytes = fallback
      end
      bytes.pack("C*")
    end

    def self.binary(str)
      s = str.to_s.dup
      s.force_encoding("ASCII-8BIT") if s.respond_to?(:force_encoding)
      s
    end
  end
end
