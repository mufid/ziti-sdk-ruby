require "ffi"
require "socket"

module Ziti
  # The zitilib part of libziti (ziti-sdk-c includes/ziti/zitilib.h). Calls that
  # wait on the Ziti event loop release the GVL (blocking: true).
  module Native
    extend FFI::Library

    ffi_lib Libziti.path

    class VersionInfo < FFI::Struct
      layout :version, :string, :revision, :string, :build_date, :string
    end

    attach_function :Ziti_lib_init, [], :void, blocking: true
    attach_function :Ziti_load_context_with_timeout, [:pointer, :string, :int], :int, blocking: true
    attach_function :Ziti_socket, [:int], :int, blocking: true
    attach_function :Ziti_bind, [:int, :uint32, :string, :string], :int, blocking: true
    attach_function :Ziti_listen, [:int, :int], :int, blocking: true
    attach_function :Ziti_accept, [:int, :pointer, :int], :int, blocking: true
    attach_function :Ziti_close, [:int], :int, blocking: true
    attach_function :Ziti_last_error, [], :int
    attach_function :ziti_errorstr, [:int], :string
    attach_function :ziti_get_version, [], :pointer

    # Without a timeout, loading an identity whose controller is down waits for
    # ever, and a call in libziti cannot be interrupted (not even by Ctrl-C).
    LOAD_TIMEOUT_MS = 30_000

    @contexts = {}
    @contexts_lock = Mutex.new

    class << self
      def version = VersionInfo.new(ziti_get_version)[:version]

      # Each Ziti_load_context call makes a new context, so share one per identity.
      def context(identity)
        @contexts_lock.synchronize { @contexts[identity] ||= load_context(identity) }
      end

      # A negative code is a Ziti error, a positive one is an errno.
      def raise_error(code, what)
        raise Error.new("#{what}: #{ziti_errorstr(code)}", code:) if code.negative?

        raise SystemCallError.new(what, code)
      end

      # Ziti_close ends the Ziti side of a socket and closes the fd. It refuses a fd
      # it does not know (a failed bind), which is still ours to close.
      def close_socket(fd)
        IO.for_fd(fd).close if Ziti_close(fd).negative?
      rescue SystemCallError
        nil
      end

      private

      def load_context(identity)
        handle = FFI::MemoryPointer.new(:uint32)
        code = Ziti_load_context_with_timeout(handle, identity, LOAD_TIMEOUT_MS)
        raise_error(code, "cannot load Ziti identity #{identity_label(identity)}") unless code.zero?

        handle.read_uint32
      end

      # The identity may be the JSON itself, which holds the private key.
      def identity_label(identity) = identity.lstrip.start_with?("{") ? "(inline JSON)" : identity.inspect
    end

    Ziti_lib_init()
  end
end
