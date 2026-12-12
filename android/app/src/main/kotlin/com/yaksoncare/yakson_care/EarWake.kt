package com.yaksoncare.yakson_care

/**
 * Whether words heard with the app closed call 부기: the same rule as
 * afterWakeWord in lib/voice.dart (keep the two alike).
 */
object EarWake {
    private val call = Regex(
        "(부\\s*기|북\\s*이|부\\s*귀|뿌\\s*기|붓\\s*기|부\\s*끼|브\\s*끼|국\\s*기)\\s*" +
            "(야|아|하|씨|님)?(?![가는를을도랑의와과한에께])",
    )

    fun called(words: String): Boolean {
        val found = call.find(words) ?: return false
        if (found.range.first > 6) return false
        val name = found.groupValues[1].replace(Regex("\\s"), "")
        val ending = found.groups[2]?.value
        if (ending == null && name in setOf("붓기", "부끼", "브끼", "국기")) return false
        if (name == "국기" && ending != "야" && ending != "아") return false
        return true
    }
}
