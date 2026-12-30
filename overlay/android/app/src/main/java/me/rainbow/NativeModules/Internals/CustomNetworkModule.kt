package me.rainbow.NativeModules.Internals

import com.facebook.react.modules.network.OkHttpClientFactory
import com.facebook.react.modules.network.OkHttpClientProvider
import okhttp3.OkHttpClient
import java.util.concurrent.TimeUnit

/**
 * E Rainbow network client factory. The upstream file was not present in
 * this fork copy, so this provides the standard React Native OkHttp client
 * with explicit timeouts suitable for public RPC endpoints.
 */
class CustomNetworkModule : OkHttpClientFactory {
    override fun createNewNetworkModuleClient(): OkHttpClient {
        return OkHttpClientProvider.createClientBuilder()
            .connectTimeout(30, TimeUnit.SECONDS)
            .readTimeout(60, TimeUnit.SECONDS)
            .writeTimeout(60, TimeUnit.SECONDS)
            .build()
    }
}
