package __PKG__

/**
 * The one job the accessibility service is allowed to act on right now.
 * Nothing is clicked unless an order is "armed" here (and not expired).
 */
object VerifyState {
    const val STAGE_IDLE = "idle"
    const val STAGE_FIND = "find"
    const val STAGE_CONFIRM = "confirm"

    @Volatile var order: String? = null
        private set
    @Volatile var deadline: Long = 0L
        private set
    @Volatile var stage: String = STAGE_IDLE
    @Volatile var lastLabels: List<String> = emptyList()

    private var callback: ((Boolean, String) -> Unit)? = null

    @Synchronized
    fun arm(orderNo: String, seconds: Long, cb: ((Boolean, String) -> Unit)? = null) {
        order = orderNo
        deadline = System.currentTimeMillis() + seconds * 1000
        stage = STAGE_FIND
        lastLabels = emptyList()
        callback = cb
    }

    fun active(): Boolean {
        val current = order ?: return false
        if (current.isBlank()) return false
        return System.currentTimeMillis() < deadline
    }

    @Synchronized
    fun finish(ok: Boolean, note: String) {
        val cb = callback
        val finishedOrder = order
        order = null
        deadline = 0L
        stage = STAGE_IDLE
        callback = null
        if (finishedOrder != null) cb?.invoke(ok, note)
    }
}
