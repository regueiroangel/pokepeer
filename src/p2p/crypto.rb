# PokePeer Online - criptografia en Ruby puro (Ruby 1.8.7 compatible).
# Game.exe no trae OpenSSL ni Digest: ChaCha20-Poly1305 (RFC 8439), el AEAD
# de WireGuard, implementado a mano y validado con los vectores del RFC en
# test/test_crypto.rb. Sin hilos, sin gems. Unos 2,5 ms por paquete en 1.8.7.
module P2P
  module Crypto
    MASK = 0xffffffff
    TAG_SIZE = 16

    def self.rotl(v, c)
      ((v << c) & MASK) | (v >> (32 - c))
    end

    def self.quarter(x, a, b, c, d)
      x[a] = (x[a] + x[b]) & MASK; x[d] = rotl(x[d] ^ x[a], 16)
      x[c] = (x[c] + x[d]) & MASK; x[b] = rotl(x[b] ^ x[c], 12)
      x[a] = (x[a] + x[b]) & MASK; x[d] = rotl(x[d] ^ x[a], 8)
      x[c] = (x[c] + x[d]) & MASK; x[b] = rotl(x[b] ^ x[c], 7)
    end

    # Bloque ChaCha20 de 64 bytes. key: 32 bytes, nonce: 12 bytes.
    def self.block(key, counter, nonce)
      state = [0x61707865, 0x3320646e, 0x79622d32, 0x6b206574] +
              key.unpack("V8") + [counter & MASK] + nonce.unpack("V3")
      x = state.dup
      10.times do
        quarter(x, 0, 4, 8, 12); quarter(x, 1, 5, 9, 13)
        quarter(x, 2, 6, 10, 14); quarter(x, 3, 7, 11, 15)
        quarter(x, 0, 5, 10, 15); quarter(x, 1, 6, 11, 12)
        quarter(x, 2, 7, 8, 13); quarter(x, 3, 4, 9, 14)
      end
      out = []
      16.times { |i| out << ((x[i] + state[i]) & MASK) }
      out.pack("V16")
    end

    def self.chacha20(key, counter, nonce, data)
      out = binary("")
      pos = 0
      while pos < data.size
        stream = block(key, counter, nonce).unpack("C*")
        chunk = data[pos, 64].unpack("C*")
        mixed = []
        chunk.size.times { |i| mixed << (chunk[i] ^ stream[i]) }
        out << mixed.pack("C*")
        counter += 1
        pos += 64
      end
      out
    end

    def self.le_int(str)
      value = 0
      bytes = str.unpack("C*")
      i = bytes.size - 1
      while i >= 0
        value = (value << 8) | bytes[i]
        i -= 1
      end
      value
    end

    def self.poly1305(key, msg)
      r = le_int(key[0, 16]) & 0x0ffffffc0ffffffc0ffffffc0fffffff
      s = le_int(key[16, 16])
      p = (1 << 130) - 5
      acc = 0
      pos = 0
      while pos < msg.size
        acc = ((acc + le_int(msg[pos, 16] + "\001")) * r) % p
        pos += 16
      end
      acc = (acc + s) & ((1 << 128) - 1)
      bytes = []
      16.times { |k| bytes << ((acc >> (8 * k)) & 0xff) }
      bytes.pack("C*")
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
