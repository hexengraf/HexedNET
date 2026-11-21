class HxNet_BioChargedFire extends BioChargedFire
    DependsOn(HxNTWeapon);

var private int DelayedGoopLoad;
#include Classes\Include\HxNTBaseProjectileFire.uci

function SaveDelayedState()
{
    DelayedGoopLoad = GoopLoad;
}

function FlashMuzzleFlash()
{
    Super.FlashMuzzleFlash();
    // TODO: Temporary fix, OU will fix it eventually.
    GotoState('');
}

function DoFireEffect()
{
    local int SavedGoopLoad;

    if (bIsDelayed)
    {
        SavedGoopLoad = GoopLoad;
        GoopLoad = DelayedGoopLoad;
        DoBaseFireEffect();
        GoopLoad = SavedGoopLoad;
    }
    else
    {
        DoBaseFireEffect();
    }
}

function Projectile SpawnHexedProjectile(Vector Start, Rotator Dir)
{
    local Projectile P;

    if (Level.NetMode == NM_Client)
    {
        ProjectileClass = class'HxNet_BioGlobPredicted';
        P = SpawnProjectile(Start, Dir);
        if (P != None)
        {
            HxNet_BioGlobPredicted(P).WeaponInfo = WeaponInfo;
        }
        return WeaponInfo.AddPredictedProjectile(P);
    }
    ProjectileClass = class'HxNet_BioGlob';
    P = WeaponInfo.AssignUniqueID(SpawnProjectile(Start, Dir));
    ProjectileClass = default.ProjectileClass;
    if (P != None)
    {
        HxNet_BioGlob(P).Client = Client;
        HexedNET.ForwardFallingProjectile(Weapon, P, GetCompensationTime(), true);
    }
    return P;
}

function Projectile SpawnProjectile(Vector Start, Rotator Dir)
{
    local BioGlob Glob;

    if (Weapon.Role == ROLE_Authority)
    {
        GotoState('');
    }
    if (GoopLoad != 0)
    {
        Glob = BioGlob(Weapon.Spawn(ProjectileClass,,, Start, Dir));
        if (Glob != None)
        {
            Glob.Damage *= DamageAtten;
            Glob.SetGoopLevel(GoopLoad);
            Glob.AdjustSpeed();
        }
        if (Weapon.Role == ROLE_Authority)
        {
            GoopLoad = 0;
            if (Weapon.AmmoAmount(ThisModeNum) <= 0)
            {
                Weapon.OutOfAmmo();
            }
        }
    }
    return Glob;
}

defaultproperties
{
    WeaponClass=class'BioRifle'
}
