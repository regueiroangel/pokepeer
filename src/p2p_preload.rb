# PokePeer Online - entrada de preload para mkxp-z (Ruby 1.8.7 compatible).
# Activar en mkxp.json con:
#   "preloadScript": ["P2P/p2p_preload.rb"]
# mkxp-z ejecuta este archivo despues de descodificar Scripts.rxdata pero antes
# de ejecutar los scripts del juego: Graphics/Input ya existen, pero todavia no
# estan Scene_Map ni las ventanas. El loader carga la logica pura y difiere el
# parche de Scene_Map#update hasta que el juego este listo. No cargar menu.rb
# directamente: p2p_loader.rb lo carga desde install (ahi su guard crea escena).
begin
  $p2p_dir = File.dirname(__FILE__)
  p2p_loader_path = File.join($p2p_dir, "p2p_loader.rb")
  if File.exist?(p2p_loader_path)
    load p2p_loader_path
  else
    begin
      Dir.mkdir($p2p_dir) if !File.exist?($p2p_dir)
      File.open(File.join($p2p_dir, "p2p.log"), "a") do |file|
        file.puts(Time.now.strftime("%Y-%m-%d %H:%M:%S") +
                  " ERROR: no existe #{p2p_loader_path}")
      end
    rescue Exception
    end
  end
rescue Exception => error
  begin
    p2p_error_dir = (defined?($p2p_dir) && $p2p_dir) ? $p2p_dir : "P2P"
    Dir.mkdir(p2p_error_dir) if !File.exist?(p2p_error_dir)
    File.open(File.join(p2p_error_dir, "p2p.log"), "a") do |file|
      file.puts(Time.now.strftime("%Y-%m-%d %H:%M:%S") +
                " ERROR en p2p_preload.rb: #{error.class}: #{error.message}")
    end
  rescue Exception
  end
end
