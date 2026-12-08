package com.hopplay.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Dns
import androidx.compose.material.icons.filled.Lock
import com.hopplay.fs.FsEntry
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Folder
import androidx.compose.material.icons.filled.FolderOpen
import androidx.compose.material.icons.filled.Movie
import androidx.compose.material.icons.filled.Subtitles
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.StarBorder
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.background
import androidx.compose.ui.platform.LocalContext
import com.hopplay.fs.TofuHostKeyVerifier
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.graphics.Color
import com.hopplay.AppViewModel
import com.hopplay.data.Connection
import com.hopplay.data.Protocol
import com.hopplay.data.SftpAuth
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.rememberCoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream

/** Content column cap so phones and tablets both get a readable measure. */
private val MaxContentWidth = 880.dp
/** Below this width the layouts stay single-column. */
private val TabletWidth = 600.dp

@Composable
fun HomeScreen(vm: AppViewModel, onAddLocal: () -> Unit) {
    var editing by remember { mutableStateOf<Connection?>(null) }
    var trustReset by remember { mutableStateOf<Connection?>(null) }
    var showHistory by remember { mutableStateOf(false) }
    val ctx = LocalContext.current
    // Start remote/D-pad focus on the first action so TV users can navigate immediately.
    val firstFocus = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { firstFocus.requestFocus() } }
    Surface(Modifier.fillMaxSize()) {
        // One scrollable column (the library no longer gets squeezed by the sections above it).
        // Content is capped at MaxContentWidth and the library switches to two columns on tablets.
        BoxWithConstraints(Modifier.fillMaxSize().statusBarsPadding(), contentAlignment = Alignment.TopCenter) {
            val columns = if (maxWidth >= TabletWidth) 2 else 1
            LazyColumn(Modifier.widthIn(max = MaxContentWidth).fillMaxSize(), contentPadding = PaddingValues(16.dp)) {
                item {
                    Text("HopPlay", style = MaterialTheme.typography.headlineLarge, color = MaterialTheme.colorScheme.primary)
                    Text("Play directly from your files. No media server required.",
                        style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Row(
                        Modifier.fillMaxWidth().padding(vertical = 16.dp).horizontalScroll(rememberScrollState()),
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Button(onClick = { editing = Connection(name = "", protocol = Protocol.SFTP, port = 22) }, modifier = Modifier.focusRequester(firstFocus)) { Text("+ SFTP") }
                        OutlinedButton(onClick = onAddLocal) { Text("+ Local") }
                        OutlinedButton(onClick = { editing = Connection(name = "", protocol = Protocol.SMB, port = 445) }) { Text("+ SMB") }
                    }
                }
                val continueWatching = vm.recentHistory.filter { !it.completed && it.positionMs > 0 }.take(3)
                if (continueWatching.isNotEmpty()) {
                    item {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text("CONTINUE WATCHING", style = MaterialTheme.typography.labelMedium,
                                color = MaterialTheme.colorScheme.secondary, modifier = Modifier.weight(1f))
                            TextButton(onClick = { showHistory = true }) { Text("History") }
                        }
                    }
                    items(continueWatching, key = { "cw|" + it.connectionId + "|" + it.path }) { h ->
                        Column(Modifier.fillMaxWidth().clickable { vm.openHistory(h) }.tvFocusRing().padding(vertical = 6.dp)) {
                            Text(h.name, maxLines = 1, overflow = TextOverflow.Ellipsis,
                                style = MaterialTheme.typography.bodyMedium)
                            Text("Resume ${com.hopplay.player.formatTime(h.positionMs)}" +
                                if (h.durationMs > 0) " / ${com.hopplay.player.formatTime(h.durationMs)}" else "",
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                }
                if (vm.favouriteFolders.isNotEmpty()) {
                    item {
                        Text("FAVOURITE FOLDERS", style = MaterialTheme.typography.labelMedium,
                            color = MaterialTheme.colorScheme.secondary)
                    }
                    items(vm.favouriteFolders.take(5), key = { it.connectionId + "|" + it.path }) { pin ->
                        val conn = vm.connections.firstOrNull { it.id == pin.connectionId }
                        if (conn != null) {
                            TextButton(onClick = { vm.openFavourite(pin) }) {
                                Icon(Icons.Filled.FolderOpen, contentDescription = null)
                                Text("  " + conn.name + " · " + pin.path.substringAfterLast('/').ifBlank { "/" },
                                    maxLines = 1, overflow = TextOverflow.Ellipsis)
                            }
                        }
                    }
                }
                item {
                    Text("LIBRARY", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.secondary,
                        modifier = Modifier.padding(top = 8.dp, bottom = 8.dp))
                    if (vm.connections.isEmpty()) Text("Add an SFTP server to browse and stream your media.",
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                items(vm.connections.chunked(columns), key = { row -> row.joinToString("|") { it.id } }) { row ->
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        row.forEach { c ->
                            ConnectionCard(
                                c, Modifier.weight(1f),
                                onOpen = { vm.openConnection(c) },
                                onHostKey = { trustReset = c },
                                onEdit = { editing = c },
                                onDelete = { vm.delete(c) },
                            )
                        }
                        repeat(columns - row.size) { Spacer(Modifier.weight(1f)) }
                    }
                }
            }
        }
    }
    if (showHistory) {
        AlertDialog(
            onDismissRequest = { showHistory = false },
            title = { Text("Playback history") },
            text = {
                LazyColumn(Modifier.heightIn(max = 420.dp)) {
                    items(vm.recentHistory, key = { it.connectionId + "|" + it.path }) { h ->
                        Row(Modifier.fillMaxWidth().padding(vertical = 5.dp),
                            verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f).clickable {
                                showHistory = false
                                vm.openHistory(h)
                            }) {
                                Text(h.name, maxLines = 2, overflow = TextOverflow.Ellipsis)
                                Text(if (h.completed) "Watched" else "Resume " +
                                    com.hopplay.player.formatTime(h.positionMs),
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    style = MaterialTheme.typography.labelSmall)
                            }
                            TextButton(onClick = { vm.removeHistory(h) }) { Text("Remove") }
                        }
                    }
                }
            },
            confirmButton = { TextButton(onClick = { showHistory = false }) { Text("Close") } },
            dismissButton = { TextButton(onClick = { vm.clearHistory() }) { Text("Clear all") } },
        )
    }
    editing?.let { c ->
        ConnectionDialog(c, onDismiss = { editing = null }, onSave = { vm.save(it); editing = null })
    }
    trustReset?.let { c ->
        val saved = TofuHostKeyVerifier.fingerprint(ctx, c.host, c.port)
        AlertDialog(
            onDismissRequest = { trustReset = null },
            title = { Text("SFTP server identity") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(c.host + ":" + (if (c.port > 0) c.port else 22))
                    Text(if (saved == null) "No server key pinned yet." else "Stored SHA-256 host key fingerprint (Base64):\n" + saved)
                    Text("Verify the server identity separately before forgetting its key. Your next connection will pin the first key received.")
                }
            },
            confirmButton = {
                TextButton(enabled = saved != null, onClick = {
                    TofuHostKeyVerifier.forget(ctx, c.host, c.port)
                    vm.deleteTrustSession(c.id)
                    trustReset = null
                }) { Text("Forget host key") }
            },
            dismissButton = { TextButton(onClick = { trustReset = null }) { Text("Cancel") } },
        )
    }
}

@Composable
private fun ConnectionDialog(initial: Connection, onDismiss: () -> Unit, onSave: (Connection) -> Unit) {
    var c by remember { mutableStateOf(initial) }
    val context = LocalContext.current
    val coroutineScope = rememberCoroutineScope()
    var keyStatus by remember { mutableStateOf<String?>(null) }
    val importPrivateKey = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) coroutineScope.launch {
            runCatching {
                val imported = withContext(Dispatchers.IO) {
                    context.contentResolver.openInputStream(uri)?.use { input ->
                        val bytes = ByteArrayOutputStream()
                        val buffer = ByteArray(4096)
                        while (true) {
                            val read = input.read(buffer)
                            if (read < 0) break
                            if (bytes.size() + read > 65_536) error("Private key exceeds 64 KiB")
                            bytes.write(buffer, 0, read)
                        }
                        bytes.toString(Charsets.UTF_8.name()).trimStart()
                    } ?: error("Unable to open private key")
                }
                require(imported.startsWith("-----BEGIN") && imported.contains("PRIVATE KEY-----")) {
                    "Expected a PEM private key"
                }
                c = c.copy(privateKeyPem = imported, sftpAuth = SftpAuth.PRIVATE_KEY)
                keyStatus = "Key imported. It will be encrypted when you save."
            }.onFailure {
                keyStatus = "Import failed: " + (it.message ?: it.javaClass.simpleName)
            }
        }
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(if (c.protocol == Protocol.SFTP) "SFTP connection" else "SMB / Windows share") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Field("Name", c.name) { c = c.copy(name = it) }
                Field("Host", c.host) { c = c.copy(host = it.trim()) }
                Field("Port", c.port.toString(), number = true) { c = c.copy(port = it.toIntOrNull() ?: 0) }
                if (c.protocol == Protocol.SMB) {
                    Field("Share name", c.share) { c = c.copy(share = it.trim()) }
                    Field("Domain (optional)", c.domain) { c = c.copy(domain = it.trim()) }
                }
                Field("User (blank = guest on SMB)", c.user) { c = c.copy(user = it) }
                if (c.protocol == Protocol.SFTP) {
                    Text("Authentication", style = MaterialTheme.typography.labelMedium)
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedButton(onClick = { c = c.copy(sftpAuth = SftpAuth.PASSWORD) }) {
                            Text(if (c.sftpAuth == SftpAuth.PASSWORD) "✓ Password" else "Password")
                        }
                        OutlinedButton(onClick = { c = c.copy(sftpAuth = SftpAuth.PRIVATE_KEY) }) {
                            Text(if (c.sftpAuth == SftpAuth.PRIVATE_KEY) "✓ SSH Key" else "SSH Key")
                        }
                    }
                    if (c.sftpAuth == SftpAuth.PRIVATE_KEY) {
                        OutlinedButton(onClick = { importPrivateKey.launch(arrayOf("*/*")) }) {
                            Text(if (c.privateKeyPem.isBlank()) "Import private key" else "Replace private key")
                        }
                        Text(if (c.privateKeyPem.isNotBlank()) "Private key loaded (stored encrypted)" else "No key imported",
                            style = MaterialTheme.typography.bodySmall)
                        Field("Key passphrase (optional)", c.keyPassphrase, secret = true) {
                            c = c.copy(keyPassphrase = it)
                        }
                        keyStatus?.let { Text(it, style = MaterialTheme.typography.bodySmall) }
                    } else {
                        Field("Password", c.password, secret = true) { c = c.copy(password = it) }
                    }
                } else {
                    Field("Password", c.password, secret = true) { c = c.copy(password = it) }
                }
                Field("Start path", c.path) { c = c.copy(path = it) }
            }
        },
        confirmButton = {
            TextButton(
                enabled = c.host.isNotBlank() && (c.protocol != Protocol.SMB || c.share.isNotBlank()) &&
                    (c.protocol != Protocol.SFTP || c.sftpAuth != SftpAuth.PRIVATE_KEY || c.privateKeyPem.isNotBlank()),
                onClick = { onSave(c.copy(name = c.name.ifBlank { c.host })) },
            ) { Text("Save") }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
    )
}

@Composable
private fun Field(label: String, value: String, secret: Boolean = false, number: Boolean = false, onChange: (String) -> Unit) {
    OutlinedTextField(
        value = value, onValueChange = onChange, label = { Text(label) }, singleLine = true,
        visualTransformation = if (secret) PasswordVisualTransformation() else androidx.compose.ui.text.input.VisualTransformation.None,
        keyboardOptions = KeyboardOptions(keyboardType = if (number) KeyboardType.Number else if (secret) KeyboardType.Password else KeyboardType.Text),
        modifier = Modifier.fillMaxWidth(),
    )
}

@Composable
fun BrowseScreen(vm: AppViewModel) {
    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.statusBarsPadding()) {
            Row(Modifier.padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClick = { if (!vm.up()) vm.home() }) {
                    Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Up one folder")
                }
                if (vm.current?.protocol == Protocol.SFTP) {
                    IconButton(onClick = vm::toggleCurrentFavourite) {
                        Icon(if (vm.isCurrentFavourite()) Icons.Filled.Star else Icons.Filled.StarBorder,
                            contentDescription = if (vm.isCurrentFavourite()) "Unpin folder" else "Pin folder",
                            tint = MaterialTheme.colorScheme.primary)
                    }
                }
                Column(Modifier.weight(1f)) {
                    Text(vm.current?.name.orEmpty(), style = MaterialTheme.typography.titleMedium, maxLines = 1)
                    Breadcrumbs(vm.stack.toList(), onJump = vm::jumpTo)
                }
            }
            Box(Modifier.fillMaxSize()) {
                when {
                    vm.loading -> CircularProgressIndicator(Modifier.align(Alignment.Center))
                    vm.error != null -> Column(
                        Modifier.align(Alignment.Center).padding(16.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Text("Error: ${vm.error}", color = MaterialTheme.colorScheme.onSurfaceVariant)
                        Button(onClick = vm::reload) { Text("Retry") }
                    }
                    vm.entries.isEmpty() -> Column(Modifier.align(Alignment.Center), horizontalAlignment = Alignment.CenterHorizontally) {
                        Icon(Icons.Filled.FolderOpen, null, Modifier.size(48.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
                        Text("Nothing playable here", color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    else -> BoxWithConstraints(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
                        // Two columns on tablets so rows are not stretched across the whole screen.
                        val columns = if (maxWidth >= TabletWidth) 2 else 1
                        LazyColumn(Modifier.widthIn(max = MaxContentWidth).fillMaxSize()) {
                            items(vm.entries.chunked(columns), key = { row -> row.joinToString("|") { it.path } }) { row ->
                                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                                    row.forEach { e -> BrowseRow(vm, e, Modifier.weight(1f)) }
                                    repeat(columns - row.size) { Spacer(Modifier.weight(1f)) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun BrowseRow(vm: AppViewModel, e: FsEntry, modifier: Modifier) {
    val playable = !e.isDir && com.hopplay.fs.MediaTypes.isPlayable(e.name)
    Row(
        modifier.heightIn(min = 52.dp)
            .clickable(enabled = e.isDir || playable) { if (e.isDir) vm.openDir(e) else vm.play(e) }
            .tvFocusRing()
            .padding(horizontal = 16.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(
            if (e.isDir) Icons.Filled.Folder else if (playable) Icons.Filled.Movie else Icons.Filled.Subtitles,
            contentDescription = null,
            tint = if (e.isDir) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Text(e.name, Modifier.weight(1f).padding(start = 16.dp), maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
private fun ConnectionCard(
    c: Connection, modifier: Modifier,
    onOpen: () -> Unit, onHostKey: () -> Unit, onEdit: () -> Unit, onDelete: () -> Unit,
) {
    Card(modifier.padding(vertical = 5.dp)) {
        Column(Modifier.fillMaxWidth().padding(12.dp)) {
            Row(Modifier.fillMaxWidth().clickable(onClick = onOpen).tvFocusRing().padding(vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically) {
                Icon(
                    when (c.protocol) {
                        Protocol.SFTP -> Icons.Filled.Lock
                        Protocol.SMB -> Icons.Filled.Dns
                        else -> Icons.Filled.Folder
                    },
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.primary,
                    modifier = Modifier.padding(end = 12.dp),
                )
                Column(Modifier.weight(1f)) {
                    Text(c.name, style = MaterialTheme.typography.titleMedium)
                    Text(if (c.protocol == Protocol.LOCAL) "On this device"
                        else "${c.protocol.name} · ${c.host}", style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, contentDescription = "Open",
                    tint = MaterialTheme.colorScheme.primary)
            }
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                if (c.protocol == Protocol.SFTP) TextButton(onClick = onHostKey) { Text("Host key") }
                if (c.protocol != Protocol.LOCAL) TextButton(onClick = onEdit) { Text("Edit") }
                TextButton(onClick = onDelete) { Text("Delete") }
            }
        }
    }
}

@Composable
private fun Breadcrumbs(stack: List<String>, onJump: (Int) -> Unit) {
    val scroll = rememberScrollState()
    LaunchedEffect(stack.size) { scroll.scrollTo(scroll.maxValue) }
    Row(Modifier.horizontalScroll(scroll), verticalAlignment = Alignment.CenterVertically) {
        stack.forEachIndexed { i, path ->
            val label = path.trimEnd('/').substringAfterLast('/').ifEmpty { "/" }
            if (i > 0) Text(" › ", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Text(
                label, style = MaterialTheme.typography.bodySmall, maxLines = 1,
                color = if (i == stack.lastIndex) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.primary,
                modifier = Modifier.clickable(enabled = i < stack.lastIndex) { onJump(i) }.padding(vertical = 6.dp),
            )
        }
    }
}
