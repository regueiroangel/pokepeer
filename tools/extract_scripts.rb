
require 'zlib'
require 'fileutils'
require 'json'

src = ARGV[0]
out = ARGV[1]
scripts = Marshal.load(File.binread(src))
FileUtils.mkdir_p(out)
index = []
scripts.each_with_index do |entry, i|
  id, name, data = entry
  begin
    code = Zlib::Inflate.inflate(data)
    err = nil
  rescue => e
    code = "# ERROR: #{e.class}: #{e.message}\n"
    err = e.message
  end
  safe = format("%03d - %s.rb", i + 1, name.to_s.gsub(/[\\\/:*?"<>|]/, '_'))
  File.binwrite(File.join(out, safe), code)
  index << { i: i + 1, id: id, name: name, bytes: code.bytesize, error: err }
end
File.write(File.join(File.dirname(out), 'scripts_index.json'), JSON.pretty_generate(index))
puts "scripts=#{scripts.length} errores=#{index.count { |x| x[:error] }} bytes=#{index.sum { |x| x[:bytes] }}"
