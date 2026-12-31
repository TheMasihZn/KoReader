// UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
package io.github.themasihzn.thoughts

import com.intellij.ide.impl.ProjectUtil
import com.intellij.openapi.actionSystem.AnAction
import com.intellij.openapi.actionSystem.AnActionEvent
import com.intellij.openapi.ui.Messages
import java.io.File

/**
 * Runs tools/corridor/threadsToGit.py over every Q/threads/*.threads.jsonl into Q/thoughts
 * (a real git repository), then opens it: IntelliJ's Git log (Alt+9 → Log) draws the tree.
 * The Q folder comes from the UNIOS_Q environment variable, default /sdcard/Q.
 */
class ShowThoughtsAction : AnAction() {
    override fun actionPerformed(e: AnActionEvent) {
        val q = File(System.getenv("UNIOS_Q") ?: "/sdcard/Q")
        val threads = File(q, "threads").listFiles { f -> f.name.endsWith(".threads.jsonl") }.orEmpty()
        val script = File(q, "tools/threadsToGit.py")
        if (threads.isEmpty() || !script.exists()) {
            Messages.showInfoMessage("No threads in ${q.path}/threads, or ${script.path} is missing.", "UniOS Thoughts")
            return
        }
        for (file in threads) {
            val target = File(q, "thoughts/" + file.name.removeSuffix(".threads.jsonl"))
            target.deleteRecursively()                              // rebuilt from the threads every time
            val exit = ProcessBuilder("python3", script.path, file.path, target.path).inheritIO().start().waitFor()
            if (exit != 0) Messages.showErrorDialog("threadsToGit failed for ${file.name}", "UniOS Thoughts")
        }
        ProjectUtil.openOrImport(File(q, "thoughts").toPath(), e.project, false)
    }
}
