class HxNet_AssaultRifle extends AssaultRifle
    config(HexedCache)
    DependsOn(HxNTWeapon)
    HideDropDown
    CacheExempt;

var private HxNTClient Client;

replication
{
    reliable if (Role < Role_Authority)
        ServerStartFireBAS, ServerStartFireBASRecon, ServerStartFireSynced, ServerStopFireBAS;
}

simulated function bool WantsLagCompensation()
{
    return class'HxNTWeapon'.static.ValidateClient(Level, Instigator, Client)
        && Client.WantsLagCompensation();
}

simulated event ClientStopFire(int Mode)
{
    local HxNTWeapon.HxBAS BAS;

    if (Role < ROLE_Authority && HxNet_AssaultGrenade(FireMode[Mode]) != None
        && WantsLagCompensation())
    {
        HxNet_AssaultGrenade(FireMode[Mode]).PrepareBAS(BAS);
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
    local HxNTWeapon.HxBAS BAS;
    local Actor ClientHit;

    if (!Pawn(Owner).Controller.IsInState('GameEnded')
        && !Pawn(Owner).Controller.IsInState('RoundEnded')
        && StartFire(Mode) && Role < ROLE_Authority)
    {
        if (!WantsLagCompensation())
        {
            ServerStartFire(Mode);
        }
        else if (HxNet_AssaultFire(FireMode[Mode]) != None)
        {
            if (HxNet_AssaultFire(FireMode[Mode]).PrepareBAS(BAS, ClientHit))
            {
                ServerStartFireBASRecon(Mode, BAS, ClientHit);
            }
            else
            {
                ServerStartFireBAS(Mode, BAS);
            }
        }
        else
        {
            ServerStartFireSynced(Mode, HxNet_AssaultGrenade(FireMode[Mode]).PrepareTimestamp());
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

function ServerStartFireBASRecon(byte Mode, HxNTWeapon.HxBAS BAS, Actor ClientHit)
{
    ServerStartFire(Mode);
    HxNet_AssaultFire(FireMode[Mode]).ApplyBAS(BAS, ClientHit, true);
}

function ServerStartFireSynced(byte Mode, float Timestamp)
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
