class HxNet_LinkGun extends LinkGun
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
        if (HxNet_LinkAltFire(FireMode[Mode]) != None)
        {
            FireType = HxNet_LinkAltFire(FireMode[Mode]).PrepareStartFire(BAS);
        }
        else
        {
            FireType = HX_NT_StartFire;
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
    HxNet_LinkAltFire(FireMode[Mode]).ApplyBAS(BAS);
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
        else if (HxNet_LinkAltFire(FireMode[Mode]) != None)
        {
            HxNet_LinkAltFire(FireMode[Mode]).SynchronizeFireTime(MaxDelay);
        }
        return FireMode[Mode].bIsFiring;
    }
    return false;
}

defaultproperties
{
    FireModeClass(0)=class'HxNet_LinkAltFire'
    FireModeClass(1)=class'HxNet_LinkFire'
}
