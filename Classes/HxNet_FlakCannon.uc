class HxNet_FlakCannon extends FlakCannon
    config(HexedCache)
    DependsOn(HxNTWeapon)
    HideDropDown
    CacheExempt;

replication
{
    reliable if (Role < Role_Authority)
        ServerStartFireBAS;
}

simulated event ClientStartFire(int Mode)
{
    local HxNTWeapon.EHxNTFireType FireType;
    local HxNTWeapon.HxBAS BAS;

    if (!Pawn(Owner).Controller.IsInState('GameEnded')
        && !Pawn(Owner).Controller.IsInState('RoundEnded')
        && StartFire(Mode) && Role < ROLE_Authority)
    {
        if (HxNet_FlakFire(FireMode[Mode]) != None)
        {
            FireType = HxNet_FlakFire(FireMode[Mode]).PrepareStartFire(BAS);
        }
        else
        {
            FireType = HxNet_FlakAltFire(FireMode[Mode]).PrepareStartFire(BAS);
        }
        switch (FireType)
        {
            case HX_NT_StartFire:
                ServerStartFire(Mode);
                break;
            case HX_NT_StartFireBAS:
                ServerStartFireBAS(Mode, BAS);
                break;
            default:
                Warn(Class$":"@FireMode[Mode].Class@"requested an unsupported StartFire RPC!");
                ServerStartFire(Mode);
                break;
        }
    }
}

function ServerStartFireBAS(byte Mode, HxNTWeapon.HxBAS BAS)
{
    ServerStartFire(Mode);
    if (HxNet_FlakFire(FireMode[Mode]) != None)
    {
        HxNet_FlakFire(FireMode[Mode]).ApplyBAS(BAS);
    }
    else
    {
        HxNet_FlakAltFire(FireMode[Mode]).ApplyBAS(BAS);
    }
}

simulated function bool StartFire(int Mode)
{
    local float MaxDelay;

    MaxDelay = Level.TimeSeconds - FireMode[Mode].NextFireTime;
    if (Super.StartFire(Mode))
    {
        if (Role < ROLE_Authority)
        {
            FireMode[Mode].bIsFiring =
                FireMode[Mode].NextFireTime <= Level.TimeSeconds + FireMode[Mode].PreFireTime;
        }
        else if (HxNet_FlakFire(FireMode[Mode]) != None)
        {
            HxNet_FlakFire(FireMode[Mode]).SynchronizeFireTime(MaxDelay);
        }
        else
        {
            HxNet_FlakAltFire(FireMode[Mode]).SynchronizeFireTime(MaxDelay);
        }
        return FireMode[Mode].bIsFiring;
    }
    return false;
}

defaultproperties
{
    FireModeClass(0)=class'HxNet_FlakFire'
    FireModeClass(1)=class'HxNet_FlakAltFire'
}
