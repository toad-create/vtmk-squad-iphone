package hu.vtmk.squad

import android.content.Context

class Store(ctx: Context) {
    private val p = ctx.getSharedPreferences("squad", Context.MODE_PRIVATE)
    var server: String
        get() = p.getString("server", "") ?: ""
        set(v) { p.edit().putString("server", v).apply() }
    var token: String
        get() = p.getString("token", "") ?: ""
        set(v) { p.edit().putString("token", v).apply() }
    var login: String
        get() = p.getString("login", "") ?: ""
        set(v) { p.edit().putString("login", v).apply() }
}
