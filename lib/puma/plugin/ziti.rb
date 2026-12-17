require "ziti/puma"

# `plugin :ziti` in config/puma.rb makes Puma accept `bind "ziti://<service>"`.
Puma::Plugin.create {}
