# A client of a Ziti service for the tests: Dial.connect returns an object with write, read and close.
require RUBY_ENGINE == "jruby" ? "dial_jvm" : "dial_libziti"
