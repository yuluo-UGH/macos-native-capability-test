# macOS Native Capability Test

This is a standalone, generic test of macOS native capabilities. It uses only a randomly generated synthetic Keychain item and has no application-specific source, service endpoint, invitation, credential, business protocol or customer data.

The manually dispatched workflow checks Intel and Apple Silicon runners on macOS 15 and macOS 26. Swift compiles a small native helper; Python invokes it as separate processes to create, read, update, read again, and delete a random Keychain item. The probe uses only accounts prefixed `com.example.native-capability-test.*` and removes its item even on failure.
