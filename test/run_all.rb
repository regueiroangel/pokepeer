#!/usr/bin/env ruby
# Suite sin gems. Ejecutar con el Ruby portable indicado en ESTADO.md.
require File.expand_path(File.join(File.dirname(__FILE__), "test_helper"))

Dir[File.join(File.dirname(__FILE__), "test_*.rb")].sort.each do |file|
  next if File.basename(file) == "test_helper.rb"
  require File.expand_path(file)
end

TinyTest.run
