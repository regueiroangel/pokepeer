# Benchmark de crypto.rb (Ruby 1.8.7 compatible, sin gems).
# Mide cuanto cuesta cada pieza para un paquete tipico del enlace (120 bytes
# de datos + 7 de cabecera autenticada) y cuantos paquetes por segundo da:
#   ruby tools/bench_crypto.rb            # usa src/p2p/crypto.rb
#   ruby tools/bench_crypto.rb otro.rb    # compara con otra version
# Importa el Ruby 1.8.7 de 32 bits (como Game.exe): alli los enteros por
# encima de 2**30-1 son Bignum y cada operacion con ellos es mucho mas lenta.
path = ARGV[0] || File.join(File.dirname(__FILE__), "..", "src", "p2p", "crypto.rb")
load path

module BenchCrypto
  def self.h(hex)
    [hex.delete(" :\n")].pack("H*")
  end

  def self.ms(n)
    t = Time.now
    n.times { |i| yield i }
    (Time.now - t) * 1000.0 / n
  end

  def self.fmt(value)
    sprintf("%.3f", value)
  end
end

C = P2P::Crypto
key = BenchCrypto.h("808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f")
nonce = BenchCrypto.h("070000004041424344454647")
aad = BenchCrypto.h("50515253c0c1c2c3c4c5c6c7")
plain = "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it."
sealed = C.seal(key, nonce, plain, aad)
ok = sealed[-16, 16].unpack("H*")[0] == "1ae10b594f09e26a7e902ecbd0600691" &&
     sealed[0, 16].unpack("H*")[0] == "d31a8d34648e60db7b86afbc53ef7ec2" &&
     C.open(key, nonce, sealed, aad) == plain
bits = (2 ** 30 - 1).class == Fixnum && (2 ** 30).class != Fixnum ? 32 : 64 rescue 64
puts "ruby #{RUBY_VERSION} #{RUBY_PLATFORM} (#{bits} bits) | #{File.basename(path)}"
puts "vector RFC 8439 2.8.2: #{ok ? 'OK' : 'MAL'}"
exit 1 unless ok

header = "PZ" + [2, 7].pack("CV")
packet = "x" * 120
n = (ENV["BENCH_N"] || 300).to_i
one_time = C.block(key, 0, nonce)[0, 32]
cipher = C.chacha20(key, 1, nonce, packet)
mac = C.mac_data(header, cipher)
sealed_packet = C.seal(key, nonce, packet, header)

# Calentar (en 1.8.7 no hay JIT, pero el GC se estabiliza).
20.times { C.seal(key, nonce, packet, header) }

t_block = BenchCrypto.ms(n * 2) { |i| C.block(key, i, nonce) }
t_chacha = BenchCrypto.ms(n) { |i| C.chacha20(key, 1, nonce, packet) }
t_poly = BenchCrypto.ms(n) { |i| C.poly1305(one_time, mac) }
t_seal = BenchCrypto.ms(n) { |i| C.seal(key, [i].pack("V") + ("\0" * 8), packet, header) }
t_open = BenchCrypto.ms(n) { |i| C.open(key, nonce, sealed_packet, header) }

puts "bloque ChaCha20 (64 B)          #{BenchCrypto.fmt(t_block)} ms"
puts "ChaCha20 de 120 B (2 bloques)   #{BenchCrypto.fmt(t_chacha)} ms"
puts "Poly1305 de #{mac.size} B              #{BenchCrypto.fmt(t_poly)} ms"
puts "seal (paquete de 120 B)         #{BenchCrypto.fmt(t_seal)} ms  (#{(1000 / t_seal).to_i} paquetes/s)"
puts "open (paquete de 120 B)         #{BenchCrypto.fmt(t_open)} ms  (#{(1000 / t_open).to_i} paquetes/s)"
