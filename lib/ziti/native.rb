require "ffi"

module Ziti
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
    attach_function :Ziti_lib_shutdown, [], :void, blocking: true
    attach_function :Ziti_last_error, [], :int
    attach_function :ziti_errorstr, [:int], :string
    attach_function :ziti_get_version, [], :pointer
    attach_function :dlopen, [:string, :int], :pointer

    # Without a timeout, loading an identity whose controller is down waits for
    # ever, and a call in libziti cannot be interrupted (not even by Ctrl-C).
    LOAD_TIMEOUT_MS = 30_000

    @contexts = {}
    @contexts_lock = Mutex.new

    class << self
      def version = VersionInfo.new(ziti_get_version)[:version]

      def context(identity)
        @contexts_lock.synchronize { @contexts[identity] ||= load_context(identity) }
      end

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
        raise_error(code, "cannot load Ziti identity #{redacted_identity(identity)}") unless code.zero?

        handle.read_uint32
      end

      def redacted_identity(identity) = identity.lstrip.start_with?("{") ? "(inline JSON)" : identity.inspect
    end

    # A forked child has none of libziti's threads. When it exits, ffi unloads libziti, and libuv then joins threads
    # that only the parent has, which segfaults on Linux. libziti has an exit handler for this, but an unload runs it
    # too late. So the child takes a reference that nobody closes: libziti stays loaded, and its handler runs in time.
    # Not needed once ziti-sdk-c bundles a libuv newer than 1.53.0 (https://github.com/libuv/libuv/pull/5438).
    loaded_by = Process.pid
    ObjectSpace.define_finalizer(@contexts) do
      dlopen(ffi_libraries.first.name, FFI::DynamicLibrary::RTLD_LAZY) unless Process.pid == loaded_by
    end

    Ziti_lib_init()

    # libziti runs a thread that only Ziti_lib_shutdown stops. ffi unloads libziti when Ruby exits, and a thread
    # that still runs then crashes the process. A finalizer, and not at_exit: Ruby runs it after the last at_exit
    # block and the last thread, and either could still call libziti, which hangs or crashes after the shutdown.
    ObjectSpace.define_finalizer(@contexts, proc { Ziti_lib_shutdown() })
  end
end
