package pt.meucloud.meu_cloud

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.FileInputStream
import java.util.concurrent.Executors

/**
 * "Enviar pasta" no Android, com o seletor de pastas do sistema (Storage Access
 * Framework). O utilizador escolhe a pasta e o sistema dá acesso só a ela: não é
 * preciso pedir permissão para ler o armazenamento todo.
 *
 * Canal "meu_cloud/folders":
 *  - pickFolder → {files: [{path, size, uri}], folders: [path]} ou null (cancelou).
 *    Os caminhos começam pelo nome da pasta escolhida, como na versão web.
 *  - read {uri, start, length} → os bytes pedidos (o envio lê o ficheiro aos bocados).
 */
class MainActivity : FlutterActivity() {
    private val io = Executors.newSingleThreadExecutor()
    private var pending: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickFolder" -> pickFolder(result)
                    "read" -> {
                        val uri = Uri.parse(call.argument<String>("uri"))
                        val start = (call.argument<Number>("start") ?: 0).toLong()
                        val length = (call.argument<Number>("length") ?: 0).toInt()
                        background(result) { read(uri, start, length) }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun pickFolder(result: MethodChannel.Result) {
        if (pending != null) {
            result.error("BUSY", "Já está um seletor aberto", null)
            return
        }
        pending = result
        startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE), PICK_FOLDER)
    }

    @Deprecated("startActivityForResult chega para um único pedido")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PICK_FOLDER) return
        val result = pending ?: return
        pending = null
        val tree = data?.data
        if (resultCode != Activity.RESULT_OK || tree == null) {
            result.success(null)
            return
        }
        background(result) { walk(tree) }
    }

    /** Percorre a pasta escolhida (e as subpastas) e devolve ficheiros e pastas. */
    private fun walk(tree: Uri): Map<String, Any> {
        val rootId = DocumentsContract.getTreeDocumentId(tree)
        val rootName = query(tree, rootId).firstOrNull { it.isDir }?.name
            ?: rootId.substringAfterLast(':').substringAfterLast('/')
        val files = mutableListOf<Map<String, Any>>()
        val folders = mutableListOf(rootName)
        val queue = ArrayDeque(listOf(rootId to rootName))
        while (queue.isNotEmpty()) {
            val (id, path) = queue.removeFirst()
            for (child in children(tree, id)) {
                val childPath = "$path/${child.name}"
                if (child.isDir) {
                    folders.add(childPath)
                    queue.add(child.id to childPath)
                } else {
                    val uri = DocumentsContract.buildDocumentUriUsingTree(tree, child.id)
                    files.add(mapOf("path" to childPath, "size" to child.size, "uri" to uri.toString()))
                }
            }
        }
        return mapOf("files" to files, "folders" to folders)
    }

    private data class Doc(val id: String, val name: String, val isDir: Boolean, val size: Long)

    private val columns = arrayOf(
        DocumentsContract.Document.COLUMN_DOCUMENT_ID,
        DocumentsContract.Document.COLUMN_DISPLAY_NAME,
        DocumentsContract.Document.COLUMN_MIME_TYPE,
        DocumentsContract.Document.COLUMN_SIZE,
    )

    private fun children(tree: Uri, parentId: String): List<Doc> =
        rows(DocumentsContract.buildChildDocumentsUriUsingTree(tree, parentId))

    private fun query(tree: Uri, id: String): List<Doc> =
        rows(DocumentsContract.buildDocumentUriUsingTree(tree, id))

    private fun rows(uri: Uri): List<Doc> {
        val out = mutableListOf<Doc>()
        contentResolver.query(uri, columns, null, null, null)?.use { c ->
            while (c.moveToNext()) {
                val mime = c.getString(2)
                out.add(
                    Doc(
                        id = c.getString(0),
                        name = c.getString(1) ?: c.getString(0),
                        isDir = mime == DocumentsContract.Document.MIME_TYPE_DIR,
                        size = if (c.isNull(3)) 0L else c.getLong(3),
                    ),
                )
            }
        }
        return out
    }

    /** Lê [length] bytes a partir de [start] (menos, se o ficheiro acabar antes). */
    private fun read(uri: Uri, start: Long, length: Int): ByteArray {
        val fd = contentResolver.openFileDescriptor(uri, "r")
            ?: throw IllegalStateException("Não foi possível abrir o ficheiro")
        fd.use {
            FileInputStream(it.fileDescriptor).use { input ->
                input.channel.position(start)
                val buffer = ByteArray(length)
                var read = 0
                while (read < length) {
                    val n = input.read(buffer, read, length - read)
                    if (n < 0) break
                    read += n
                }
                return if (read == length) buffer else buffer.copyOf(read)
            }
        }
    }

    /** Corre [work] fora da thread da interface e responde na thread principal. */
    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        io.execute {
            try {
                val value = work()
                runOnUiThread { result.success(value) }
            } catch (e: Exception) {
                runOnUiThread { result.error("IO", e.message ?: e.toString(), null) }
            }
        }
    }

    companion object {
        private const val CHANNEL = "meu_cloud/folders"
        private const val PICK_FOLDER = 4101
    }
}
