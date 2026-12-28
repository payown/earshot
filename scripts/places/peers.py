"""Exercise only the synthetic output of PlacesLibraryTests.threeWayReplay."""
import json
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

import stable
ANDROID = "a8d49b4d55d77cea47d6531e91d0143adf92437a"
home = Path.home()
android = home / "code/earshot-android"
fixture = Path(sys.argv[1])
data = json.loads(fixture.read_bytes())
assert data["device"] == "abc123ab" and len(data["records"]) == 4
assert set(r["id"] for r in data["records"]) == {
    "sub:09157359a856586c", "episode:4b565f53a6d8d395",
    "folder:6e317bcd6839e887", "folder:259aa8ef98a8b91d",
}
from quill.core.podcasts.models import PodcastEpisode
from quill.core.podcasts.subscriptions import PodcastLibrary
from quill.core.sync.listening_places import device_file_path
from quill.core.sync.places_interchange import sync_interchange


def source(name):
    path = "src/main/java/media/payown/earshot/" + name + ".kt"
    return subprocess.check_output(["git", "-C", android, "show", ANDROID + ":" + path], text=True)


def kotlin(tmp, reply):
    cache = home / ".gradle/caches/modules-2/files-2.1"
    jars = ["org.jetbrains.kotlin/kotlin-" + item + "/2.2.20"
            for item in ("stdlib", "compiler-embeddable", "script-runtime")]
    jars += ["org.jetbrains.kotlin/kotlin-reflect/2.1.20", "org.jetbrains/annotations/13.0",
             "org.jetbrains.kotlinx/kotlinx-coroutines-core-jvm/1.8.0",
             "com.google.code.gson/gson/2.13.2", "org.json/json/20250517"]
    jars += ["com.squareup.okhttp3/okhttp/4.12.0", "com.squareup.okio/okio-jvm/3.6.0"]
    cp = os.pathsep.join(str(next((cache / jar).glob("*/*.jar"))) for jar in jars)
    for name in ("Places", "StrictJson", "Exchange", "Window"):
        (tmp / (name + ".kt")).write_text(source(name))
    digest = "fun hash(" + source("Feeds").split("fun hash(", 1)[1].split("\n\n", 1)[0]
    (tmp / "Transaction.kt").write_text("""package androidx.room
import media.payown.earshot.Library
suspend fun <T> Library.withTransaction(block: suspend () -> T) = block()
""")
    (tmp / "TreeStore.kt").write_text(Path(__file__).with_name("TreeStore.kt").read_text())
    digest += "\nfun secure(" + source("Feeds").split("fun secure(", 1)[1].split("\n\n", 1)[0]
    digest += "\nfun overflow(" + source("Plus").split("fun overflow(", 1)[1].split("\n}", 1)[0] + "\n}"
    (tmp / "Replay.kt").write_text("""package media.payown.earshot
import java.security.MessageDigest\nimport okhttp3.HttpUrl.Companion.toHttpUrl
import java.io.File
import java.time.Instant
""" + digest + """
fun main(args: Array<String>) {
    val ios = Places.read(File(args[0]).readBytes(), "abc123ab", Instant.parse("2027-01-01T12:00:00Z"), true)
    val desktop = Places.read(File(args[1]).readBytes(), "1234abcd", Instant.parse("2027-01-01T12:00:00Z"), true)
    for (rows in listOf(ios, desktop)) {
        check(rows.size == 4)
        val sub = rows.single { it.id.startsWith("sub:") }.row
        check(sub.getJSONArray("folders").length() == 2)
        check(sub.getJSONObject("prefs").getDouble("speed") == 1.5)
        check(rows.single { it.id.startsWith("episode:") }.position == 2000L)
    }
    val result = Places.merge(emptyMap(), ios + desktop, "abcdef12")
    check(result.size == 4 && Places.merge(result, ios + desktop, "abcdef12") == result)
    println("Android parser and three-way replay passed")\n    tree(args)
}
""")
    java = os.getenv("JAVA", "/opt/homebrew/opt/openjdk/bin/java")
    subprocess.run([java, "-XX:ActiveProcessorCount=1", "-XX:+UseSerialGC", "-Xmx384m", "-cp", cp, "org.jetbrains.kotlin.cli.jvm.K2JVMCompiler",
                    "-no-stdlib", "-no-reflect", "-cp", cp, "-d", str(tmp), *tmp.glob("*.kt")], check=True)
    tree = fixture.with_name("places-tree.json")
    response = tmp / "android-tree.json"
    subprocess.run([java, "-XX:ActiveProcessorCount=1", "-cp", cp + os.pathsep + str(tmp),
                    "media.payown.earshot.ReplayKt", fixture, reply, tree, response], check=True)
    subprocess.run([sys.executable, "-B", Path(__file__).with_name("tree.py"), tmp, response], check=True)


with TemporaryDirectory() as directory:
    tmp = Path(directory)
    remote = tmp / "remote"
    local = tmp / "desktop"
    local.mkdir()
    peer = device_file_path(remote, "abc123ab")
    peer.parent.mkdir(parents=True)
    peer.write_bytes(fixture.read_bytes())
    library = PodcastLibrary()

    def sync():
        sync_interchange(data_dir=local, remote_dir=remote, device_id="1234abcd",
                         device_label="Synthetic desktop", library=library, save_library=lambda _: None,
                         share_subscriptions=True, include_labels=False)

    from unittest.mock import patch
    from quill.core.sync import subscriptions_sync
    with patch.object(subscriptions_sync, "_now", return_value="2026-12-27T17:19:31Z"):
        sync()
    assert len(library.shows) == 1
    show = library.shows[0]
    episode = PodcastEpisode("guid", "Test", "https://example.org/song")
    show.episodes.append(episode)
    sync()
    assert episode.position_ms == 2000
    assert library.effective_settings(show).speed == 1.5
    folders = {f.name: f for f in library.folders}
    assert folders["History"].parent_folder_id == folders["Books"].id
    reply = device_file_path(remote, "1234abcd")
    assert peer.read_bytes() == fixture.read_bytes()
    print("QUILL replay passed", flush=True)
    kotlin(tmp, reply)
    # Fixed dates keep the synthetic evidence independent of the wall clock.
    def record(step):
        with patch.object(subscriptions_sync, "_now", return_value=f"2026-12-29T08:00:0{step}Z"):
            sync()
        document = json.loads(reply.read_bytes())
        document["written_at"] = f"2026-12-29T08:00:0{step}Z"
        if len(sys.argv) == 3:
            (Path(sys.argv[2]) / f"cast-{step}.json").write_text(json.dumps(document, sort_keys=True, indent=2) + "\n")
        return {r["id"]: r for r in document["records"]}

    sub = "sub:09157359a856586c"
    folders["History"].name = "Archives"
    show.folder_id = folders["Books"].id
    library.apply_show_override(show, speed=1.75)
    edited = record(1)
    assert edited[sub]["prefs"]["speed"] == 1.75
    assert edited[sub]["folders"][0] == "folder:6e317bcd6839e887"
    assert edited["folder:259aa8ef98a8b91d"]["name"] == "Archives"
    library.remove_show(show.id)
    deleted = record(2)
    assert deleted[sub]["deleted"]
    assert library.add_show(show)
    restored = record(3)
    assert restored[sub].get("deleted") is not True
    assert len(library.shows) == 1
    before = library.add_folder("Synthetic")
    created = record(4)
    key = next(key for key, row in created.items() if row.get("name") == "Synthetic")
    library.delete_folder(before.id)
    removed = record(5)
    assert key not in removed  # Observed limitation. No folder tombstone.
    print("Cast edit, move, speed, unfollow, refollow and folder lifecycle checked")
