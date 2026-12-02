package eu.byphil.aishcompanion

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class TopicsTest {
    private val articles = listOf(
        listOf("AI", "Privacy", "Law"),
        listOf("AI", "Privacy"),
        listOf("AI", "Chips"),
        listOf("Chips", "Energy"),
        listOf("Law", "Politics"),
    )

    @Test fun cleanDropsTheLanguageMarkBlanksAndRepeats() {
        assertEquals(listOf("AI", "Law"), Topics.clean(listOf(" AI ", "🌐 en", "", "ai", "Law")))
    }

    @Test fun rankedByCountThenAlphabet() {
        assertEquals(listOf("AI" to 3, "Chips" to 2, "Law" to 2, "Privacy" to 2, "Energy" to 1, "Politics" to 1), Topics.all(articles).map { it.name to it.count })
    }

    @Test fun relatedCountsArticlesThatCarryEveryChosenTopic() {
        assertEquals(listOf("Privacy" to 2, "Chips" to 1, "Law" to 1), Topics.related(articles, listOf("AI")).map { it.name to it.count })
        assertEquals(listOf("Law" to 1), Topics.related(articles, listOf("AI", "Privacy")).map { it.name to it.count })
        assertTrue(Topics.related(articles, listOf("Energy", "AI")).isEmpty())
    }

    @Test fun beyondIsWhatSharesNoArticleButOneWithTheRing() {
        val ring = Topics.related(articles, listOf("AI"))
        val out = Topics.beyond(articles, listOf("AI"), ring, 4)
        assertEquals(listOf("Energy" to "Chips", "Politics" to "Law"), out.map { it.topic.name to it.via })
    }

    @Test fun togetherNamesTheChosenInOneOrder() {
        assertEquals(Topics.together(listOf("Law", "ai")), Topics.together(listOf("ai", "Law")))
    }

    @Test fun theNetSitsInItsRoomAndLeavesAboveAndBelowFree() {
        val (middle, around) = NetLayout.positions(6, 360f)
        assertEquals(6, around.size)
        assertEquals(180f, middle.x, 0.01f)
        around.forEach { assertTrue(it.y - NetLayout.LARGE >= -0.01f && it.y + NetLayout.LARGE <= NetLayout.HEIGHT + 0.01f) }
        // the places straight above and below the middle are not used
        around.forEach { assertTrue(Math.abs(it.x - middle.x) > 1f) }
    }

    @Test fun cornersAreFreeAndNotGivenTwice() {
        val (middle, around) = NetLayout.positions(6, 360f)
        val spots = NetLayout.corners(listOf(0, 1, 2, 3, 4), middle, around, 360f)
        val used = spots.filterNotNull()
        assertEquals(used.size, used.toSet().size)
        assertTrue(used.size <= 4)
        assertNull(NetLayout.corners(listOf(9), middle, around, 360f)[0])
    }

    @Test fun theRadiusGrowsWithTheCount() {
        assertEquals(NetLayout.LARGE, NetLayout.radius(5, 5), 0.01f)
        assertTrue(NetLayout.radius(1, 5) in NetLayout.SMALL..NetLayout.LARGE)
        assertTrue(NetLayout.radius(1, 5) < NetLayout.radius(4, 5))
    }
}
