# Google Mobile Ads / Play Services
-keep class com.google.android.gms.ads.** { *; }
-keep class com.google.android.gms.internal.ads.** { *; }

# Google Play Billing Library
-keep class com.android.billingclient.api.** { *; }

# WorkManager / Room (Google Mobile Ads SDK の内部依存による R8 削除防止)
-keep class androidx.work.impl.** { *; }
-keep class * extends androidx.room.RoomDatabase {
    <init>();
}
