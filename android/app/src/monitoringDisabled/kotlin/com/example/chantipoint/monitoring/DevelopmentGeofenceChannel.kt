package com.example.chantipoint.monitoring

import android.content.Context
import io.flutter.plugin.common.BinaryMessenger

/** Normal builds contain no geofencing implementation, receiver or dependency. */
@Suppress("UNUSED_PARAMETER")
class DevelopmentGeofenceChannel(context: Context, messenger: BinaryMessenger) {
    fun resume() {}
    fun pause() {}
    fun close() {}
}
