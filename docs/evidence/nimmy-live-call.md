# Nimmy Live | 21 December 2026

Agent Builder reported RUNNING for Nimmy version abv_3cxd5t5pxn7 with google/gemini-3.8-live, Aoede and interruptible greeting. This is deployment evidence only. No call recording was enabled for this check.

Voice → Live call → Start live call publishes a mic track and subscribes to remote speech. Interruption during answers depends on Gemini Live speech detection. The app keeps publishing while Nimmy speaks. The Aurora Bloom orb reads participant speaking state and levels. This route has no tool executor. Single-command capture retains its separate transport.

Use an authenticated full AI Brain build. POST /api/v1/voice/token?mode=realtime dispatches Nimmy. Legacy clients still dispatch nimmy-voice. Deploy the router update before testing. A local or chat-only APK can instead use the short-lived token field from an authenticated realtime response for the Nimmy project. Never put server credentials in the APK, logs or issues. The app clears the field on use or backgrounding.

Checks pending on Android hardware
- Join after granting mic access. Confirm a greeting and observe remote level motion.
- Ask for slow counting in Hindi. Interrupt at three with “Ruko, sirf blue bolo”. Check audio actually cuts out and counting never resumes. Repeat on speaker and headphones, including mid-greeting.
- End while connecting and during speech. Lock or background the phone. Verify the Android mic indicator clears and private audio stops. Confirm no automatic rejoin.
- Check expired credentials, offline start, agent absence and an old token endpoint. Each failure should allow a fresh user-initiated call.
