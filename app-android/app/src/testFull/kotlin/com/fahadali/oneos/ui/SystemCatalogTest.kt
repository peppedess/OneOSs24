package com.fahadali.oneos.ui

import com.fahadali.oneos.R
import com.fahadali.oneos.core.model.Images
import com.fahadali.oneos.core.model.OneiosGpuSupport
import com.fahadali.oneos.core.model.OneiosSystem.Offer
import com.fahadali.oneos.core.model.SystemFamily
import com.fahadali.oneos.core.root.RootScript.Verb
import com.fahadali.oneos.session.AndroidRomPolicy
import com.fahadali.oneos.session.OneosLegacyData
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SystemCatalogTest {
    private fun defaults(offer: Offer = Offer.LISTED, macos: Boolean = true) =
        SystemCatalog.cards(offer, macos) { error("Android ROM catalogue was evaluated without opt-in") }

    @Test fun androidIsOffByDefaultAndUnavailablePhonesGetNoPlatformCards() {
        assertFalse(AndroidRomPolicy.DEFAULT)
        val empty = defaults(Offer.UNAVAILABLE)
        assertTrue(empty.isEmpty())
        assertNull(SystemCatalog.selected(empty, "IOS"))
    }

    @Test fun oneMacOsIsAvailableOnNonS24UltraPhonesWithEligibleGpuAndAsksDisclaimerOnce() {
        for (offer in listOf(Offer.LISTED, Offer.AUTOMATIC)) {
            for (facts in listOf(
                OneiosGpuSupport.Facts("SCG13", "SCG13", "SM8450", "adreno", "", "1.1.0"),
                OneiosGpuSupport.Facts("SM-S9010", "r0q", "SM8450", "adreno", "", "1.1.0"),
                OneiosGpuSupport.Facts("SM-S938B", "pa3q", "SM8750", "adreno", "Adreno 830", "1.3.0"),
                OneiosGpuSupport.Facts("SM-S948U", "m3q", "SM8850", "adreno", "Adreno 840", "1.3.0"),
                OneiosGpuSupport.Facts("Pixel 9", "tokay", "Tensor G4", "mali", "Mali-G715", "1.3.0"),
            )) {
                assertTrue(OnemacosSystem.supported(facts))
                assertFalse(OnemacosSystem.testedOn(facts.model))
                assertTrue(OnemacosSystem.needsDisclaimer(facts.model, accepted = false))
                assertFalse(OnemacosSystem.needsDisclaimer(facts.model, accepted = true))
                val cards = defaults(offer, OnemacosSystem.supported(facts))
                assertEquals(listOf(Platform.IOS, Platform.MACOS), cards.map { it.platform })
                assertTrue(cards.all { it.supported })
                assertEquals(1, SystemCatalog.selected(cards, "MACOS"))
            }
        }
    }

    @Test fun oneMacOsStaysVisibleButRefusedOnUnsupportedIkernelGpus() {
        for (facts in listOf(
            OneiosGpuSupport.Facts("SM-A556E", "a55x", "s5e8845", "samsung", "Samsung Xclipse 530", "1.3.0"),
            OneiosGpuSupport.Facts("SM-A346E", "a34x", "MT6877", "mali", "Mali-G68 MC4", "1.3.0"),
            OneiosGpuSupport.Facts("SM-A165F", "a16", "MT6789", "mali", "Mali-G57 MC2", "1.3.0"),
            OneiosGpuSupport.Facts("SM-S921B", "e1s", "s5e9945", "samsung", "", "1.1.0"),
        )) {
            assertFalse(OnemacosSystem.supported(facts))
            val cards = defaults(Offer.LISTED, OnemacosSystem.supported(facts))
            assertEquals(listOf(Platform.IOS, Platform.MACOS), cards.map { it.platform })
            assertTrue(cards.first().supported)
            assertFalse(cards.last().supported)
            assertEquals(0, SystemCatalog.selected(cards, "MACOS"))
        }
    }

    @Test fun galaxyS24UltraNeedsNoDisclaimerAndRestoresOneMacOsCard() {
        for (model in listOf("SM-S928B", "SM-S928U1", " sm-s928w ")) {
            assertTrue(OnemacosSystem.testedOn(model))
            assertFalse(OnemacosSystem.needsDisclaimer(model, accepted = false))
            val facts = OneiosGpuSupport.Facts(model, "e3q", "SM8650", "adreno", "Adreno 750", "1.3.0")
            val cards = defaults(macos = OnemacosSystem.supported(facts))
            assertEquals(listOf(Platform.IOS, Platform.MACOS), cards.map { it.platform })
            assertTrue(cards.all { it.supported })
            assertEquals(1, SystemCatalog.selected(cards, "MACOS"))
        }
    }

    @Test fun platformTabsFollowTheCardsEvenWhenMacSetupIsUnavailable() {
        for (supported in listOf(false, true)) {
            val cards = defaults(macos = supported)
            assertEquals(listOf(R.string.app_name, R.string.onemacos_name), cards.map { it.platform?.tabLabel })
            assertEquals(listOf("IOS", "MACOS"), cards.map { it.key })
        }
    }

    @Test fun migratedAndStaleChoicesFallBackToIosWithoutLosingAMacSelection() {
        val cards = defaults()
        val legacy = """<map><string name="last_card_family">PIXEL</string></map>""".toByteArray()
        val imported = OneosLegacyData.parse("oneos_navigation", legacy)["last_card_family"] as String
        assertEquals(0, SystemCatalog.selected(cards, imported))
        for (family in SystemFamily.entries) assertEquals(0, SystemCatalog.selected(cards, family.name))
        assertEquals(0, SystemCatalog.selected(cards, null))
        assertEquals(0, SystemCatalog.selected(cards, "retired"))
        assertEquals(1, SystemCatalog.selected(cards, Platform.MACOS.name))
        assertEquals(0, SystemCatalog.selected(defaults(macos = false), Platform.MACOS.name))
    }

    @Test fun optInAddsRomsAndOptOutIgnoresTheirSelection() {
        val image = Images.FIND_N6
        val rom = CatalogEntry(image.name, image, 0, true)
        val cards = SystemCatalog.cards(Offer.LISTED, macosSupported = true, androidRoms = true) { listOf(rom) }
        assertEquals(defaults() + rom, cards)
        assertEquals(2, SystemCatalog.selected(cards, image.family.name))
        assertEquals(0, SystemCatalog.selected(defaults(), image.family.name))
        assertEquals(listOf(rom), SystemCatalog.cards(Offer.UNAVAILABLE, true, true) { listOf(rom) })
    }

    @Test fun optOutBlocksGuestCommandsAndKeepsRecoveryAndAppUpdates() {
        assertEquals(listOf(Verb.RECOVER, Verb.SELFUPDATE), Verb.entries.filter { AndroidRomPolicy.allows(it, false) })
        assertTrue(Verb.entries.all { AndroidRomPolicy.allows(it, true) })
    }
}
