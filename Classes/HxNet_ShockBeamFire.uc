class HxNet_ShockBeamFire extends ShockBeamFire
    DependsOn(HxNTWeapon);

#include Classes\Include\HxNTBaseInstantFire.uci

function SpawnBeamEffect(Vector Start,
                         Rotator Dir,
                         Vector HitLocation,
                         Vector HitNormal,
                         int ReflectNum)
{
    if (Level.NetMode != NM_Client && ReflectNum == 0 && WantsLagCompensation())
    {
        BeamEffectClass = class'HxNet_ShockBeamEffect';
        Super.SpawnBeamEffect(Start, Dir, HitLocation, HitNormal, ReflectNum);
        BeamEffectClass = default.BeamEffectClass;
    }
    else
    {
        Super.SpawnBeamEffect(Start, Dir, HitLocation, HitNormal, ReflectNum);
    }
}

function DoTrace(Vector Start, Rotator Dir)
{
    if (WantsLagCompensation())
    {
        class'HxNTWeapon'.static.InstantFireTrace(
            HexedNET, Self, Start, Dir, GetCompensationTime(), ExpectedHit, bUseCSC);
    }
    else
    {
        Super.DoTrace(Start, Dir);
    }
}

function ApplyWeaponOffsetAndSpread()
{
    local Vector X;
    local Vector Y;
    local Vector Z;

    GetAxes(BASAim, X, Y, Z);
    BASStart += X * class'ShockProjFire'.Default.ProjSpawnOffset.X;
    if (!Weapon.WeaponCentered())
    {
        BASStart += Weapon.Hand * Y * class'ShockProjFire'.Default.ProjSpawnOffset.Y
            + Z * class'ShockProjFire'.Default.ProjSpawnOffset.Z;
    }
    BASAim = Rotator(
        Vector(BASAim)
        + WeaponInfo.Generator.RandVect() * WeaponInfo.Generator.RandFloat() * Spread);
}

defaultproperties
{
    bClientFireEffect=true
    WeaponClass=class'ShockRifle'
}
