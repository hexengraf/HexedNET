class HxNet_AssaultRifle extends AssaultRifle
    config(HexedCache)
    DependsOn(HxNTWeapon)
    HideDropDown
    CacheExempt;

replication
{
    reliable if (Role < Role_Authority)
        ServerStartFireBAS, ServerStartFireCSC, ServerStartFireSYN, ServerStopFireBAS;
}

simulated event ClientStopFire(int Mode)
{
    local HxNTWeapon.HxBAS BAS;

    if (Role < ROLE_Authority && HxNet_AssaultGrenade(FireMode[Mode]) != None
        && HxNet_AssaultGrenade(FireMode[Mode]).PrepareStopFire(BAS))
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
    local Actor ExpectedHit;

    if (!Pawn(Owner).Controller.IsInState('GameEnded')
        && !Pawn(Owner).Controller.IsInState('RoundEnded')
        && StartFire(Mode) && Role < ROLE_Authority)
    {
        if (HxNet_AssaultFire(FireMode[Mode]) != None)
        {
            FireType = HxNet_AssaultFire(FireMode[Mode]).PrepareStartFire(BAS, ExpectedHit);
        }
        else
        {
            FireType = HxNet_AssaultGrenade(FireMode[Mode]).PrepareStartFire(BAS);
        }
        switch (FireType)
        {
            case HX_NT_StartFire:
                ServerStartFire(Mode);
                break;
            case HX_NT_StartFireBAS:
                ServerStartFireBAS(Mode, BAS);
                break;
            case HX_NT_StartFireCSC:
                ServerStartFireCSC(Mode, BAS, ExpectedHit);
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
        HxNet_AssaultGrenade(FireMode[Mode]).ApplyBAS(BAS);
    }
    ServerStopFire(Mode);
}

function ServerStartFireBAS(byte Mode, HxNTWeapon.HxBAS BAS)
{
    ServerStartFire(Mode);
    HxNet_AssaultFire(FireMode[Mode]).ApplyBAS(BAS);
}

function ServerStartFireCSC(byte Mode, HxNTWeapon.HxBAS BAS, Actor ExpectedHit)
{
    ServerStartFire(Mode);
    HxNet_AssaultFire(FireMode[Mode]).ApplyBAS(BAS);
    HxNet_AssaultFire(FireMode[Mode]).ApplyCSC(ExpectedHit);
}

function ServerStartFireSYN(byte Mode, float Timestamp)
{
    ServerStartFire(Mode);
    HxNet_AssaultGrenade(FireMode[Mode]).ApplyTimestamp(Timestamp);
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
        else if (HxNet_AssaultFire(FireMode[Mode]) != None)
        {
            HxNet_AssaultFire(FireMode[Mode]).SynchronizeFireTime(MaxDelay);
        }
        return FireMode[Mode].bIsFiring;
    }
    return false;
}

defaultproperties
{
    FireModeClass(0)=class'HxNet_AssaultFire'
    FireModeClass(1)=class'HxNet_AssaultGrenade'
}
