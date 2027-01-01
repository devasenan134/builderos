package cc.craftingtable.builderos

import android.app.Application
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.json.Json
import java.time.LocalDate
import java.time.OffsetDateTime

internal val android.content.Context.prefs by preferencesDataStore("builderos")
private val KEY_URL = stringPreferencesKey("server_url")
private val KEY_ID = stringPreferencesKey("access_client_id")
private val KEY_SECRET = stringPreferencesKey("access_client_secret")
private val KEY_MAP = stringPreferencesKey("map_settings")

/** The saved server and Access token; also read by the background check. */
internal suspend fun android.content.Context.savedConfig(): ServerConfig = prefs.data.first().let {
    ServerConfig(it[KEY_URL] ?: BuildConfig.DEFAULT_SERVER, it[KEY_ID].orEmpty(), it[KEY_SECRET].orEmpty())
}

sealed interface UpdateState {
    data object Idle : UpdateState
    data object Checking : UpdateState
    data object UpToDate : UpdateState
    data class Available(val release: GitHubRelease, val downloading: Boolean = false) : UpdateState
    data class Failed(val why: String) : UpdateState
}

data class UiState(
    val org: OrgState = OrgState(),
    val live: LiveReport = LiveReport(),
    val loaded: OffsetDateTime? = null,
    val error: String? = null,
    val config: ServerConfig = ServerConfig(BuildConfig.DEFAULT_SERVER),
    val update: UpdateState = UpdateState.Idle,
) {
    val today: String get() = LocalDate.now().toString()
}

class AppViewModel(app: Application) : AndroidViewModel(app) {
    private val _ui = MutableStateFlow(UiState())
    val ui: StateFlow<UiState> = _ui
    val map = MapStage()
    private val api get() = Api(_ui.value.config)
    private var saving: kotlinx.coroutines.Job? = null

    init {
        map.onChange = { s ->
            saving?.cancel()      // a slider sends many values; keep the last
            saving = viewModelScope.launch { delay(300); app.prefs.edit { it[KEY_MAP] = Json.encodeToString(s) } }
        }
        viewModelScope.launch {
            app.prefs.data.first()[KEY_MAP]?.let { saved -> runCatching { Json.decodeFromString<MapSettings>(saved) }.getOrNull() }?.let { map.change(it, save = false) }
        }
        viewModelScope.launch {
            val saved = app.savedConfig()
            _ui.update { it.copy(config = saved) }
            checkForUpdate()
            while (true) {   // same 20 s refresh as the Mac app
                refresh()
                delay(20_000)
            }
        }
    }

    /** Who is working right now. Runs only while the app is on screen. */
    suspend fun watchLive() {
        var misses = 0
        while (true) {
            try {
                val r = api.live()
                misses = 0
                _ui.update { it.copy(live = r) }
            } catch (e: kotlinx.coroutines.CancellationException) { throw e } catch (e: Exception) {
                if (++misses == 3) _ui.update { it.copy(live = LiveReport()) }   // old lights are worse than none
            }
            delay(5_000)
        }
    }

    fun refresh() = viewModelScope.launch {
        try {
            val s = api.state()
            _ui.update { it.copy(org = s, loaded = OffsetDateTime.now(), error = null) }
        } catch (e: Exception) {
            _ui.update { it.copy(error = e.message) }
        }
    }

    private fun update(u: UpdateState) = _ui.update { it.copy(update = u) }

    fun checkForUpdate() = viewModelScope.launch {
        update(UpdateState.Checking)
        update(try {
            val r = Updates.latest()
            if (Updates.isNewer(r.version, BuildConfig.VERSION_NAME)) UpdateState.Available(r) else UpdateState.UpToDate
        } catch (e: Exception) { UpdateState.Failed(e.message ?: "Couldn't reach GitHub") })
    }

    fun installUpdate() = viewModelScope.launch {
        val r = (_ui.value.update as? UpdateState.Available)?.takeIf { !it.downloading }?.release ?: return@launch
        update(UpdateState.Available(r, downloading = true))
        try {
            Updates.install(getApplication(), Updates.download(getApplication(), r))
            update(UpdateState.Available(r))
        } catch (e: Exception) { update(UpdateState.Failed(e.message ?: "The update failed")) }
    }

    /** Run a change, then reload. Returns an error message or null. */
    suspend fun perform(work: suspend (Api) -> Unit): String? {
        val err = try { work(api); null } catch (e: Exception) { e.message ?: "Failed" }
        refresh().join()
        return err
    }

    fun move(id: String, to: TaskStatus) = viewModelScope.launch {
        _ui.update { s -> s.copy(org = s.org.copy(tasks = s.org.tasks.map { if (it.id == id) it.copy(status = to) else it })) }
        perform { it.setStatus(id, to) }?.let { e -> _ui.update { it.copy(error = e) } }
    }

    fun saveConfig(c: ServerConfig) = viewModelScope.launch {
        getApplication<Application>().prefs.edit {
            it[KEY_URL] = c.baseUrl; it[KEY_ID] = c.accessClientId; it[KEY_SECRET] = c.accessClientSecret
        }
        _ui.update { it.copy(config = c) }
        refresh()
    }
}
