package media.payown.earshot

import java.io.File
import java.time.Instant
import kotlinx.coroutines.runBlocking
import org.json.JSONObject

// JVM-only transaction adapter. No Android provider, Room or emulator implied.
data class Show(val url: String, val title: String, val followed: Boolean = true, val speed: Float = 1f, val created: Long = 1)
data class Folder(val id: String, val name: String, val parent: String?)
data class Membership(val folder: String, val feed: String)
data class Journal(val key: String, val stamp: Long, val source: String = "", val json: String = "", val deleted: Boolean = false)
data class Progress(val id: String, val ms: Long, val changed: Long)

class Library {
    val shows = mutableMapOf<String, Show>()
    val groups = mutableMapOf<String, Folder>()
    val memberships = mutableSetOf<Membership>()
    private val journal = mutableMapOf<String, Journal>()
    fun store() = this
    fun allShows() = shows.values.toList()
    fun folderList() = groups.values.toList()
    fun events() = journal.values.toList()
    fun event(key: String) = journal[key]
    fun record(e: Journal) { journal[e.key] = e }
    fun save(show: Show) { shows[show.url] = show }
    fun save(folder: Folder) { groups[folder.id] = folder }
    fun save(member: Membership) { memberships.add(member) }
    fun files(url: String) = memberships.filter { it.feed == url }
    fun feedsIn(id: String) = memberships.filter { it.folder == id }.map { it.feed }
    fun remove(member: Membership) { memberships.remove(member) }
    fun remove(folder: Folder) { groups.remove(folder.id) }
    fun unlink(id: String) { memberships.removeAll { it.folder == id } }
    fun identities(url: String): List<ExportPosition> = error("Unexpected playback lookup")
    fun exportPage(key: String): List<ExportPosition> = error("Unexpected playback export")
    fun progress(id: String): Progress? = error("Unexpected progress")
    fun played(id: String, value: Boolean): Unit = error("Unexpected playback")
    fun checkpoint(value: Progress): Unit = error("Unexpected checkpoint")
}

fun tree(args: Array<String>) = runBlocking {
    val db = Library()
    val consent = Consent("abcdef12", library = true, approved = setOf("https://example.org/feed"))
    val exchange = Exchange(db, consent)
    val ios = Places.read(File(args[2]).readBytes(), "abc123ab", Instant.parse("2027-01-01T12:00:00Z"), true)
    val first = exchange.receive(ios) { null }
    check(first.shows == 1 && first.folders == 3 && first.held == 0)
    val leaf = db.groups.values.single { it.name == "Late" }
    check(db.groups[leaf.parent]?.name == "Talk")
    check(db.groups[db.groups[leaf.parent]?.parent]?.name == "Radio")
    check(db.memberships.size == 2 && db.shows.values.single().speed == 1.25f)
    val bytes = exchange.snapshot()
    File(args[3]).writeBytes(bytes)
    val replay = exchange.receive(ios) { null }
    check(replay.shows == 0 && replay.folders == 0 && replay.held == 0)
    fun records(raw: ByteArray) = JSONObject(String(raw)).getJSONArray("records").toString()
    check(records(exchange.snapshot()) == records(bytes))
    println("Android Exchange receive, snapshot and replay passed with a disposable JVM store")
}
