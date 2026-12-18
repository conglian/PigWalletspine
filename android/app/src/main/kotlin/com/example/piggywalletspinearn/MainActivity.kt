package com.example.piggywalletspinearn

import android.app.Activity
import android.app.ActivityManager
import android.content.ComponentName
import android.content.Intent
import android.os.Bundle

class MainActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val gameComponent = ComponentName(this, GameActivity::class.java)
        val game = GameActivity.current?.takeUnless { it.isFinishing || it.isDestroyed }
        val fromHistory = intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        val restoreOnly = intent.action == Intent.ACTION_MAIN || fromHistory
        val gameIntent = Intent(this, GameActivity::class.java).apply {
            if (fromHistory) {
                action = Intent.ACTION_MAIN
            } else {
                action = intent.action
                setDataAndType(intent.data, intent.type)
                intent.categories?.forEach { addCategory(it) }
                putExtras(intent)
            }
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }

        val restored = game?.taskId == taskId ||
            ((restoreOnly || game != null) && restoreGameTask(gameComponent, game?.taskId))
        if (restored) {
            if (!restoreOnly) game?.deliverEntryIntent(gameIntent)
        } else {
            startActivity(gameIntent)
        }
        finish()
    }

    private fun restoreGameTask(component: ComponentName, activeTaskId: Int?): Boolean {
        for (candidate in getSystemService(ActivityManager::class.java).appTasks) {
            try {
                val task = candidate.taskInfo ?: continue
                if (task.persistentId != activeTaskId && task.baseIntent.component != component) continue
                // Bring back the existing stack with its current top Activity.
                candidate.moveToFront()
                return true
            } catch (_: IllegalArgumentException) {
                // The task can disappear between enumeration and restoration.
            }
        }
        return false
    }
}
