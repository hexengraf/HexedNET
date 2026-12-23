class HxNet_ShockRifle extends ShockRifle
    config(HexedCache)
    DependsOn(HxNTWeapon)
    HideDropDown
    CacheExempt;

var private HxNTClient Client;

replication
{
    reliable if (Role < ROLE_Authority)
        ServerStartFireBAS, ServerStartFireCSC;
}

simulated function bool WantsLagCompensation()
{
    return class'HxNTWeapon'.static.ValidateClient(Level, Instigator, Client)
        && Client.WantsLagCompensation();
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
        if (HxNet_ShockBeamFire(FireMode[Mode]) != None)
        {
            FireType = HxNet_ShockBeamFire(FireMode[Mode]).PrepareStartFire(BAS, ExpectedHit);
        }
        else
        {
            FireType = HxNet_ShockProjFire(FireMode[Mode]).PrepareStartFire(BAS);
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
    if (HxNet_ShockBeamFire(FireMode[Mode]) != None)
    {
        HxNet_ShockBeamFire(FireMode[Mode]).ApplyBAS(BAS);
    }
    else
    {
        HxNet_ShockProjFire(FireMode[Mode]).ApplyBAS(BAS);
    }
}

function ServerStartFireCSC(byte Mode, HxNTWeapon.HxBAS BAS, Actor ExpectedHit)
{
    ServerStartFire(Mode);
    HxNet_ShockBeamFire(FireMode[Mode]).ApplyBAS(BAS);
    HxNet_ShockBeamFire(FireMode[Mode]).ApplyCSC(ExpectedHit);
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
        else if (HxNet_ShockBeamFire(FireMode[Mode]) != None)
        {
            HxNet_ShockBeamFire(FireMode[Mode]).SynchronizeFireTime(MaxDelay);
        }
        else
        {
            HxNet_ShockProjFire(FireMode[Mode]).SynchronizeFireTime(MaxDelay);
        }
        return FireMode[Mode].bIsFiring;
    }
    return false;
}

defaultproperties
{
    FireModeClass(0)=class'HxNet_ShockBeamFire'
    FireModeClass(1)=class'HxNet_ShockProjFire'
}
