#!/usr/bin/env ruby
# Inserta o reemplaza un script antes de Main en Scripts.rxdata.
# Uso:
#   ruby inject_script.rb <Scripts.rxdata> <nombre> <archivo.rb>
#   ruby inject_script.rb <Scripts.rxdata> <nombre> --remove
require 'zlib'

path = ARGV[0]
name = ARGV[1]
file = ARGV[2]

abort "Uso: ruby inject_script.rb <Scripts.rxdata> <nombre> <archivo.rb|--remove>" if !path || !name || !file
abort "No existe: #{path}" if !File.exist?(path)

original = File.binread(path)
scripts = Marshal.load(original)
scripts.reject! { |e| e[1] == name }

if file != "--remove"
  abort "No existe: #{file}" if !File.exist?(file)
  if name == "Main"
    abort "No se puede reemplazar Main con esta herramienta"
  end
  code = File.binread(file)
  entry = [Time.now.to_i, name, Zlib::Deflate.deflate(code, Zlib::BEST_COMPRESSION)]
  index = scripts.length
  scripts.each_with_index do |e, i|
    if e[1] == "Main"
      index = i
      break
    end
  end
  scripts.insert(index, entry)
  puts "Insertado '#{name}' en la posicion #{index} (antes de Main)."
else
  puts "Eliminado '#{name}' si existia."
end

backup = path + ".bak"
if !File.exist?(backup)
  File.binwrite(backup, original)
  puts "Backup: #{backup}"
end

File.binwrite(path, Marshal.dump(scripts))
puts "Scripts totales: #{scripts.length}"
