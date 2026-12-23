class HxNet_BioRifle extends BioRifle
    config(HexedCache)
    DependsOn(HxNTWeapon)
    HideDropDown
    CacheExempt;

replication
{
    reliable if (Role < Role_Authority)
        ServerStartFireBAS, ServerStartFireSYN, ServerStopFireBAS;
}

simulated event ClientStopFire(int Mode)
{
    local HxNTWeapon.HxBAS BAS;

    if (Role < ROLE_Authority && HxNet_BioChargedFire(FireMode[Mode]) != None
        && HxNet_BioChargedFire(FireMode[Mode]).PrepareStopFire(BAS))
    {
        StopFire(Mode);
        ServerStopFireBAS(Mode, BAS);
    }
    else
    {
        Super.ClientStopFire(Mode);
    }
}

simulated event ClientStartFire(int Mode)
{
    local HxNTWeapon.EHxNTFireType FireType;
    local HxNTWeapon.HxBAS BAS;

    if (!Pawn(Owner).Controller.IsInState('GameEnded')
        && !Pawn(Owner).Controller.IsInState('RoundEnded')
        && StartFire(Mode) && Role < ROLE_Authority)
    {
        if (HxNet_BioFire(FireMode[Mode]) != None)
        {
            FireType = HxNet_BioFire(FireMode[Mode]).PrepareStartFire(BAS);
        }
        else
        {
            FireType = HxNet_BioChargedFire(FireMode[Mode]).PrepareStartFire(BAS);
        }
        switch (FireType)
        {
            case HX_NT_StartFire:
                ServerStartFire(Mode);
                break;
            case HX_NT_StartFireBAS:
                ServerStartFireBAS(Mode, BAS);
                break;
            case HX_NT_StartFireSYN:
                ServerStartFireSYN(Mode, BAS.Timestamp);
                break;
            default:
                Warn(Class$":"@FireMode[Mode].Class@"requested an unsupported StartFire RPC!");
                ServerStartFire(Mode);
                break;
        }
    }
}

function ServerStopFireBAS(byte Mode, HxNTWeapon.HxBAS BAS)
{
    if (FireMode[Mode].bIsFiring)
    {
        HxNet_BioChargedFire(FireMode[Mode]).ApplyBAS(BAS);
    }
    ServerStopFire(Mode);
}

function ServerStartFireBAS(byte Mode, HxNTWeapon.HxBAS BAS)
{
    ServerStartFire(Mode);
    HxNet_BioFire(FireMode[Mode]).ApplyBAS(BAS);
}

function ServerStartFireSYN(byte Mode, float Timestamp)
{
    ServerStartFire(Mode);
    HxNet_BioChargedFire(FireMode[Mode]).ApplyTimestamp(Timestamp);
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
        else if (HxNet_BioFire(FireMode[Mode]) != None)
        {
            HxNet_BioFire(FireMode[Mode]).SynchronizeFireTime(MaxDelay);
        }
        return FireMode[Mode].bIsFiring;
    }
    return false;
}

defaultproperties
{
    FireModeClass(0)=class'HxNet_BioFire'
    FireModeClass(1)=class'HxNet_BioChargedFire'
}
