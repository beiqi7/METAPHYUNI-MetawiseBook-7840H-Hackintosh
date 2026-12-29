/*
 * SSDT-DEEPIDLE.dsl — Decompiled ASL source matching EFI/ACPI/SSDT-DEEPIDLE.aml
 *
 * Upstream: lhdswl/mechrevo-wujie14-macos-tahoe (MIT or GPL-2.0-only)
 * Purpose:  Expose Darwin-only \_SB.LPS0 and \_GPE.LXEN returning 1 so XNU enters
 *           Deep Idle (IOPMSystemSleepType == 7) when paired with PhxS0ix.kext.
 *           Windows / Linux receive 0 unmodified.
 *
 * Binary verification (SSDT-DEEPIDLE.aml):
 *   Size:   161 bytes
 *   SHA256: f1e0165bd4d1f75bd567d87b5440006bb6afbbfaa9a1c22f0edce98954d8b738
 */
DefinitionBlock ("", "SSDT", 2, "S0IX", "DEEPIDLE", 0x00001000)
{
    Scope (\_SB)
    {
        Method (LPS0, 0, NotSerialized)
        {
            If (_OSI ("Darwin"))
            {
                Debug = "S0IX: \\_SB.LPS0 evaluated"
                Return (One)
            }

            Return (Zero)
        }
    }

    Scope (\_GPE)
    {
        Method (LXEN, 0, NotSerialized)
        {
            If (_OSI ("Darwin"))
            {
                Debug = "S0IX: \\_GPE.LXEN evaluated"
                Return (One)
            }

            Return (Zero)
        }
    }
}
