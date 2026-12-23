class HxNet_AssaultFire extends AssaultFire
    DependsOn(HxNTWeapon);

#include Classes\Include\HxNTBaseInstantFire.uci

function DoTrace(Vector Start, Rotator Dir)
{
    if (Level.NetMode == NM_Client || !WantsLagCompensation())
    {
        Super.DoTrace(Start, Dir);
    }
    else
    {
        class'HxNTWeapon'.static.InstantFireTrace(
            HexedNET, Self, Start, Dir, GetCompensationTime(), ExpectedHit, bUseCSC);
    }
}

function ApplyWeaponOffsetAndSpread()
{
    local float ActualSpread;

    if (bEarlyFireEffect)
    {
        if (Level.TimeSeconds - LastFireTime > 0.5)
        {
            ActualSpread = Default.Spread;
        }
        else
        {
            ActualSpread = FMin(Spread + 0.02, 0.12);
        }
    }
    else
    {
        ActualSpread = Spread;
    }
    BASAim = Rotator(
        Vector(BASAim)
        + WeaponInfo.Generator.RandVect() * WeaponInfo.Generator.RandFloat() * ActualSpread);
}

defaultproperties
{
    bClientFireEffect=true
    WeaponClass=class'AssaultRifle'
}
