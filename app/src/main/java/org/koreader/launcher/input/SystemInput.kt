package org.koreader.launcher.input

import android.app.Activity
import android.app.Dialog
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.text.Editable
import android.text.InputType
import android.text.TextWatcher
import android.view.Gravity
import android.view.KeyEvent
import android.view.ViewGroup
import android.view.WindowManager
import android.view.inputmethod.InputMethodManager
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout

/**
 * The phone's own keyboard (Gboard, Samsung Keyboard, voice typing, swipe...) for UniOS.
 *
 * KOReader draws its own keyboard, so Android's input method never sees its text fields.
 * This opens a one-line field at the bottom of the screen, gives it the system keyboard,
 * and lets Lua mirror whatever is in that field into the UniOS text field that has focus.
 *
 * Lua polls [state] (about 10 times a second while open), which returns
 * "seq<TAB>status<TAB>dels<TAB>text":
 *   seq     grows on every change, so Lua can skip unchanged polls
 *   status  0 closed, 1 open, 2 closed by the user (Done, Back)
 *   dels    backspaces pressed while the field was already empty
 *           (they delete text in UniOS that was there before the field opened)
 *   text    the field's whole text, composing text included
 *
 * Everything that touches views runs on the UI thread; the counters are read from the Lua thread.
 */
object SystemInput {
    const val CLOSED = 0
    const val OPEN = 1
    const val DONE = 2

    @Volatile private var seq = 0
    @Volatile private var status = CLOSED
    @Volatile private var dels = 0
    @Volatile private var text = ""

    private var dialog: Dialog? = null

    /** Encodes the state the way Lua reads it. Pure, so it can be unit tested. */
    fun encode(seq: Int, status: Int, dels: Int, text: String): String = "$seq\t$status\t$dels\t$text"

    fun state(): String = encode(seq, status, dels, text)

    private fun changed() { seq += 1 }

    fun open(activity: Activity, hint: String) {
        activity.runOnUiThread {
            dialog?.let { if (it.isShowing) it.dismiss() }
            text = ""
            dels = 0
            status = OPEN
            changed()

            val field = EditText(activity).apply {
                this.hint = hint
                inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE or
                    InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
                maxLines = 4
                setTextColor(Color.BLACK)
                setHintTextColor(Color.GRAY)
                setBackgroundColor(Color.WHITE)
                textDirection = android.view.View.TEXT_DIRECTION_FIRST_STRONG
                addTextChangedListener(object : TextWatcher {
                    override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
                    override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {}
                    override fun afterTextChanged(s: Editable?) {
                        this@SystemInput.text = s?.toString() ?: ""
                        changed()
                    }
                })
                // A backspace on an empty field still means "delete": pass it on to UniOS.
                setOnKeyListener { _, keyCode, event ->
                    if (keyCode == KeyEvent.KEYCODE_DEL && event.action == KeyEvent.ACTION_DOWN && length() == 0) {
                        dels += 1
                        changed()
                        true
                    } else false
                }
            }
            val done = Button(activity).apply {
                this.text = "✓"
                setOnClickListener { dialog?.dismiss() }
            }
            val row = LinearLayout(activity).apply {
                orientation = LinearLayout.HORIZONTAL
                setBackgroundColor(Color.WHITE)
                setPadding(8, 4, 8, 4)
                addView(field, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
                addView(done, LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT))
            }

            val d = Dialog(activity)
            d.requestWindowFeature(android.view.Window.FEATURE_NO_TITLE)
            d.setContentView(row)
            d.setCanceledOnTouchOutside(false)
            d.setOnDismissListener {
                if (status == OPEN) {
                    status = DONE
                    changed()
                }
                if (dialog === d) dialog = null
            }
            d.window?.let { w ->
                w.setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
                w.setGravity(Gravity.BOTTOM)
                w.setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
                // UniOS stays touchable above the field, and is not dimmed: you see the text arrive.
                w.addFlags(WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL)
                w.clearFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND)
                w.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_VISIBLE or
                    WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
            }
            dialog = d
            d.show()
            field.requestFocus()
            field.post {
                val imm = activity.getSystemService(Activity.INPUT_METHOD_SERVICE) as InputMethodManager
                imm.showSoftInput(field, InputMethodManager.SHOW_IMPLICIT)
            }
        }
    }

    fun close(activity: Activity) {
        activity.runOnUiThread {
            dialog?.dismiss()
            dialog = null
            status = CLOSED
            changed()
        }
    }
}
