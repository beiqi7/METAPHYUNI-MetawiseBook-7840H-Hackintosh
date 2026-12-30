/*
 * SPDX-License-Identifier: LicenseRef-MITNC-1.1
 * Rights-Reserved: TDM reserved under EU 2019/790 Art. 4(3), subject to LICENSE
 *
 * Xuanpai Xuanzhixing (Ryzen 7 7840H / H_EC):
 * 1) ADP1._PSR -> XPSR: skip AMD ALIB/AFN4/E000 on Darwin (fixes ExternalConnected=No
 *    and eliminates 10 ACPI Errors every 60 s).
 * 2) BAT0._STA -> XSTA: check H_EC.OKEC before reading ECWR on Darwin (fixes early-boot
 *    ACPI Errors and BAT0._STA=0).
 * 3) BAT0._BIF -> XBIF: firmware leaves BPK1[4] (Design Voltage) as Ones (0xFFFFFFFF).
 *    SMCBatteryManager only substitutes 12000 mV when Design Voltage == 0, so dividing
 *    69,993 mWh by 0xFFFFFFFF yields 0 and disables mWh->mAh conversion, causing 70 Wh
 *    (0x11169 / 0x10BE7 mWh) to overflow 16-bit B0FC/B0RM (4457 / 3047 -> 72% instead
 *    of 98-100%). Setting BPK1[4] = B1FV (11550 mV) restores exact mAh (6060 mAh).
 * Windows/Linux fall through to XPSR()/XSTA()/XBIF() unmodified.
 */
DefinitionBlock ("", "SSDT", 2, "XUAN", "BATTFIX", 0x00001001)
{
    External (_SB_.PCI0.SBRG.H_EC, DeviceObj)
    External (_SB_.PCI0.SBRG.H_EC.OKEC, IntObj)
    External (_SB_.PCI0.SBRG.H_EC.ECWR, FieldUnitObj)
    External (_SB_.PCI0.SBRG.H_EC.B1DC, FieldUnitObj)
    External (_SB_.PCI0.SBRG.H_EC.B1FV, FieldUnitObj)
    External (_SB_.PCI0.SBRG.H_EC.B1FC, FieldUnitObj)
    External (_SB_.PCI0.SBRG.H_EC.ADP1, DeviceObj)
    External (_SB_.PCI0.SBRG.H_EC.ADP1.XPSR, MethodObj)
    External (_SB_.PCI0.SBRG.H_EC.BAT0, DeviceObj)
    External (_SB_.PCI0.SBRG.H_EC.BAT0.XSTA, MethodObj)
    External (_SB_.PCI0.SBRG.H_EC.BAT0.XBIF, MethodObj)

    Scope (\_SB.PCI0.SBRG.H_EC.ADP1)
    {
        Method (_PSR, 0, NotSerialized)
        {
            If (_OSI ("Darwin"))
            {
                If (\_SB.PCI0.SBRG.H_EC.OKEC)
                {
                    Return ((\_SB.PCI0.SBRG.H_EC.ECWR & One))
                }

                Return (One)
            }

            Return (XPSR ())
        }
    }

    Scope (\_SB.PCI0.SBRG.H_EC.BAT0)
    {
        Method (_STA, 0, NotSerialized)
        {
            If (_OSI ("Darwin"))
            {
                If (\_SB.PCI0.SBRG.H_EC.OKEC)
                {
                    If ((\_SB.PCI0.SBRG.H_EC.ECWR & 0x02))
                    {
                        Return (0x1F)
                    }

                    Return (0x0B)
                }

                Return (0x1F)
            }

            Return (XSTA ())
        }

        Method (_BIF, 0, Serialized)
        {
            If (_OSI ("Darwin"))
            {
                Name (BPK1, Package (0x0D)
                {
                    Zero,
                    Ones,
                    Ones,
                    One,
                    0x2D1E,
                    Zero,
                    Zero,
                    0x64,
                    Zero,
                    "Li-ion Real Battery",
                    "123456789",
                    "Lion",
                    "AMD Battery"
                })
                If (\_SB.PCI0.SBRG.H_EC.OKEC)
                {
                    Local0 = \_SB.PCI0.SBRG.H_EC.B1DC
                    Local1 = \_SB.PCI0.SBRG.H_EC.B1FV
                    Local2 = \_SB.PCI0.SBRG.H_EC.B1FC
                    If ((Local1 != Zero))
                    {
                        BPK1 [0x04] = Local1
                    }
                    Else
                    {
                        Local1 = 0x2D1E
                    }

                    BPK1 [One] = ((Local0 * Local1) / 0x03E8)
                    BPK1 [0x02] = ((Local0 * Local1) / 0x03E8)
                    If (Local2)
                    {
                        BPK1 [0x05] = (((Local2 * Local1) / 0x03E8) / 0x0A)
                        BPK1 [0x06] = (((Local2 * Local1) / 0x03E8) / 0x19)
                        BPK1 [0x07] = (((Local0 * Local1) / 0x03E8) / 0x64)
                    }
                }

                Return (BPK1)
            }

            Return (XBIF ())
        }
    }
}
