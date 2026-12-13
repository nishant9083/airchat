# Flutter engine and plugins
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-dontwarn io.flutter.embedding.**

# Play Core is referenced by the Flutter engine for deferred components,
# which AirChat does not use.
-dontwarn com.google.android.play.core.**

# flutter_local_notifications stores scheduled notifications with Gson.
-keep class com.dexterous.** { *; }

# flutter_callkit_incoming reads its call parameters by field name.
-keep class com.hiennv.flutter_callkit_incoming.** { *; }
