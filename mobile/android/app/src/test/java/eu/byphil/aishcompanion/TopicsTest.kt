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

    @Test fun circlesNeverOverlapAndTheClusterIsWiderThanTall() {
        for (radii in listOf(listOf(1f), listOf(1f, 1f), listOf(1f, .8f, .7f, .6f, .5f, .5f), List(6) { .5f })) {
            val c = CirclePacking.centers(radii, 0.05f)
            assertEquals(radii.size, c.size)
            for (a in radii.indices) for (b in a + 1 until radii.size)
                org.junit.Assert.assertTrue(kotlin.math.hypot(c[a].x - c[b].x, c[a].y - c[b].y) >= radii[a] + radii[b] + 0.049f)
            val (places, sized, height) = CirclePacking.fit(radii, 360f, 220f)
            org.junit.Assert.assertTrue(height <= 220.01f)
            places.indices.forEach { org.junit.Assert.assertTrue(places[it].x - sized[it] >= -0.01f && places[it].x + sized[it] <= 360.01f) }
            assertEquals(null, CirclePacking.target(places[0], places, sized, 0))
            if (radii.size > 1) assertEquals(1, CirclePacking.target(places[1], places, sized, 0))
        }
    }

    @Test fun moreUsedTopicsGetLargerCircles() {
        val r = CirclePacking.radii(listOf(9, 4, 1))
        org.junit.Assert.assertTrue(r[0] > r[1] && r[1] > r[2])
    }

    @Test fun bothOrEither() {
        org.junit.Assert.assertTrue(Topics.carries(listOf("a"), listOf("a", "b"), true))
        org.junit.Assert.assertFalse(Topics.carries(listOf("a"), listOf("a", "b"), false))
        org.junit.Assert.assertTrue(Topics.carries(emptyList(), emptyList(), true))
    }
}
