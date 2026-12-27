module Archipelago

// Traps that must wait for a suitable moment, or that last for a while.
// Waiting traps and remaining durations are stored in quest facts, so they survive a save and reload.
public class APDelayedTrapSystem extends ScriptableSystem {
    private let tickScheduled: Bool;
    // Remaining ticks (about one per second) before another trap can start
    private let cooldownTicks: Int32;

    // ===== LIFECYCLE =====

    private func OnPlayerAttach(request: ref<PlayerAttachRequest>) -> Void {
        if this.GetRemaining("ap_trp_metroStrike") == 0 {
            this.UnlockFastTravel();
        }
        this.ScheduleTick();
    }

    // Returns false when the trap is not handled by this system
    public func QueueTrap(trap: String) -> Bool {
        let trapIds: array<String> = APDelayedTrapSystem.GetTrapIds();
        if !ArrayContains(trapIds, trap) {
            return false;
        }
        this.SetPendingCount(trap, this.GetPendingCount(trap) + 1);
        this.ScheduleTick();
        return true;
    }

    public static func GetTrapIds() -> array<String> {
        return [
            "ap_trp_weaponJam",
            "ap_trp_legLock",
            "ap_trp_ramLeak",
            "ap_trp_arasakaTax",
            "ap_trp_metroStrike"
        ];
    }

    private func GetPendingCount(trap: String) -> Int32 {
        return GameInstance.GetQuestsSystem(this.GetGameInstance()).GetFact(StringToName(s"\(trap)_pending"));
    }

    private func SetPendingCount(trap: String, count: Int32) -> Void {
        GameInstance.GetQuestsSystem(this.GetGameInstance()).SetFact(StringToName(s"\(trap)_pending"), count);
    }

    private func GetRemaining(trap: String) -> Int32 {
        return GameInstance.GetQuestsSystem(this.GetGameInstance()).GetFact(StringToName(s"\(trap)_remaining"));
    }

    private func SetRemaining(trap: String, ticks: Int32) -> Void {
        GameInstance.GetQuestsSystem(this.GetGameInstance()).SetFact(StringToName(s"\(trap)_remaining"), ticks);
    }

    private func ScheduleTick() -> Void {
        if this.tickScheduled {
            return;
        }
        this.tickScheduled = true;
        let callback: ref<APDelayedTrapTick> = new APDelayedTrapTick();
        callback.trapSystem = this;
        GameInstance.GetDelaySystem(this.GetGameInstance()).DelayCallback(callback, 1.0, false);
    }

    public func OnTick() -> Void {
        this.tickScheduled = false;

        let player: ref<PlayerPuppet> = GameInstance.GetPlayerSystem(this.GetGameInstance()).GetLocalPlayerMainGameObject() as PlayerPuppet;
        let canTrigger: Bool = this.IsInGameplay(player);

        if IsDefined(player) {
            this.UpdateWeaponJam(player, canTrigger);
            this.UpdateLegLock(player, canTrigger);
            this.UpdateMetroStrike();
        }

        let keepTicking: Bool = false;
        if this.cooldownTicks > 0 {
            this.cooldownTicks -= 1;
        }
        for trap in APDelayedTrapSystem.GetTrapIds() {
            let count: Int32 = this.GetPendingCount(trap);
            // A trap that is still running must end before the next one of the same type
            if count > 0 && canTrigger && this.cooldownTicks == 0 && this.GetRemaining(trap) == 0 && this.TryTrigger(trap, player) {
                count -= 1;
                this.SetPendingCount(trap, count);
                this.cooldownTicks = 5;
                APLogger.LogInfo(s"Delayed trap triggered: \(trap)");
            }
            keepTicking = keepTicking || count > 0 || this.GetRemaining(trap) > 0;
        }

        if keepTicking || this.cooldownTicks > 0 {
            this.ScheduleTick();
        }
    }

    private func TryTrigger(trap: String, player: ref<PlayerPuppet>) -> Bool {
        switch trap {
            case "ap_trp_weaponJam":
                return this.TryStartWeaponJam(player);
            case "ap_trp_legLock":
                return this.TryStartLegLock(player);
            case "ap_trp_ramLeak":
                return this.TryRamLeak(player);
            case "ap_trp_arasakaTax":
                return this.TryArasakaTax(player);
            case "ap_trp_metroStrike":
                return this.TryStartMetroStrike();
            default:
                return false;
        }
    }

    // ===== HELPERS =====

    // V is alive and under the player's control: no scripted scene, braindance or Johnny sequence
    private func IsInGameplay(player: ref<PlayerPuppet>) -> Bool {
        if !IsDefined(player) || player.IsReplacer() || player.IsDead() {
            return false;
        }
        let braindance: ref<BraindanceSystem> = GameInstance.GetScriptableSystemsContainer(this.GetGameInstance()).Get(n"BraindanceSystem") as BraindanceSystem;
        if IsDefined(braindance) && braindance.GetIsInBraindance() {
            return false;
        }
        return PlayerPuppet.GetSceneTier(player) == 1;
    }

    private func IsCarrying(player: ref<PlayerPuppet>) -> Bool {
        return player.GetPlayerStateMachineBlackboard().GetBool(GetAllBlackboardDefs().PlayerStateMachine.Carrying);
    }

    private func ShowWarning(text: String) -> Void {
        let message: SimpleScreenMessage;
        message.isShown = true;
        message.duration = 4.0;
        message.message = text;
        let definitions: ref<UI_NotificationsDef> = GetAllBlackboardDefs().UI_Notifications;
        GameInstance.GetBlackboardSystem(this.GetGameInstance()).Get(definitions).SetVariant(definitions.WarningMessage, ToVariant(message), true);
    }

    // ===== WEAPON JAM =====

    private func TryStartWeaponJam(player: ref<PlayerPuppet>) -> Bool {
        if VehicleComponent.IsMountedToVehicle(this.GetGameInstance(), player) || this.IsCarrying(player) {
            return false;
        }
        // The game already restricts weapons here (fist fight, shooting range, quest...)
        let restrictions: array<CName> = [n"NoWeapons", n"NoCombat", n"Firearms", n"FirearmsNoUnequip", n"FirearmsNoSwitch", n"OneHandedFirearms", n"Melee", n"Fists"];
        for restriction in restrictions {
            if StatusEffectSystem.ObjectHasStatusEffectWithTag(player, restriction) {
                return false;
            }
        }
        this.SetRemaining("ap_trp_weaponJam", 20);
        this.ApplyWeaponJam(player);
        this.ShowWarning("Weapon Jam");
        return true;
    }

    private func ApplyWeaponJam(player: ref<PlayerPuppet>) -> Void {
        if !StatusEffectSystem.ObjectHasStatusEffect(player, t"GameplayRestriction.NoWeapons") {
            StatusEffectHelper.ApplyStatusEffect(player, t"GameplayRestriction.NoWeapons");
        }
        // The restriction only prevents drawing a weapon, so put away the one in hand
        if IsDefined(GameObject.GetActiveWeapon(player)) {
            let request: ref<EquipmentSystemWeaponManipulationRequest> = new EquipmentSystemWeaponManipulationRequest();
            request.owner = player;
            request.requestType = EquipmentManipulationAction.UnequipWeapon;
            GameInstance.GetScriptableSystemsContainer(this.GetGameInstance()).Get(n"EquipmentSystem").QueueRequest(request);
        }
    }

    private func UpdateWeaponJam(player: ref<PlayerPuppet>, canContinue: Bool) -> Void {
        let remaining: Int32 = this.GetRemaining("ap_trp_weaponJam");
        if remaining <= 0 {
            return;
        }
        remaining -= 1;
        // Stop at once when a scene starts, it may need a weapon
        if !canContinue {
            remaining = 0;
        }
        this.SetRemaining("ap_trp_weaponJam", remaining);
        if remaining > 0 {
            this.ApplyWeaponJam(player);
        } else {
            StatusEffectHelper.RemoveStatusEffect(player, t"GameplayRestriction.NoWeapons", 1u);
        }
    }

    // ===== LEG LOCK =====

    private func TryStartLegLock(player: ref<PlayerPuppet>) -> Bool {
        if VehicleComponent.IsMountedToVehicle(this.GetGameInstance(), player)
            || this.IsCarrying(player)
            || StatusEffectSystem.ObjectHasStatusEffectWithTag(player, n"NoJump") {
            return false;
        }
        this.SetRemaining("ap_trp_legLock", 30);
        StatusEffectHelper.ApplyStatusEffect(player, t"GameplayRestriction.NoJump");
        this.ShowWarning("Leg Lock");
        return true;
    }

    private func UpdateLegLock(player: ref<PlayerPuppet>, canContinue: Bool) -> Void {
        let remaining: Int32 = this.GetRemaining("ap_trp_legLock");
        if remaining <= 0 {
            return;
        }
        remaining -= 1;
        if !canContinue {
            remaining = 0;
        }
        this.SetRemaining("ap_trp_legLock", remaining);
        if remaining > 0 {
            // The game removes the same restriction when V drops a body
            if !StatusEffectSystem.ObjectHasStatusEffect(player, t"GameplayRestriction.NoJump") {
                StatusEffectHelper.ApplyStatusEffect(player, t"GameplayRestriction.NoJump");
            }
        } else {
            // While V carries a body the restriction belongs to the game, which removes it afterwards
            if !this.IsCarrying(player) {
                StatusEffectHelper.RemoveStatusEffect(player, t"GameplayRestriction.NoJump");
            }
        }
    }

    // ===== RAM LEAK =====

    private func TryRamLeak(player: ref<PlayerPuppet>) -> Bool {
        let game: GameInstance = this.GetGameInstance();
        let playerId: StatsObjectID = Cast<StatsObjectID>(player.GetEntityID());
        let statPools: ref<StatPoolsSystem> = GameInstance.GetStatPoolsSystem(game);
        // Wait until V has a cyberdeck and some RAM to lose
        if GameInstance.GetStatsSystem(game).GetStatValue(playerId, gamedataStatType.HasCyberdeck) <= 0.0 {
            return false;
        }
        let memory: Float = statPools.GetStatPoolValue(playerId, gamedataStatPoolType.Memory, false);
        if memory < 1.0 {
            return false;
        }
        statPools.RequestChangingStatPoolValue(playerId, gamedataStatPoolType.Memory, -memory, player, false, false);
        this.ShowWarning("RAM Leak");
        return true;
    }

    // ===== ARASAKA TAX =====

    // 10% of V's eddies, 10,000 at most
    public static func GetTaxAmount(money: Int32) -> Int32 {
        return Min(money / 10, 10000);
    }

    private func TryArasakaTax(player: ref<PlayerPuppet>) -> Bool {
        let transactions: ref<TransactionSystem> = GameInstance.GetTransactionSystem(this.GetGameInstance());
        let tax: Int32 = APDelayedTrapSystem.GetTaxAmount(transactions.GetItemQuantity(player, MarketSystem.Money()));
        // Nothing to take yet, wait until V has some money
        if tax <= 0 {
            return false;
        }
        transactions.RemoveItem(player, MarketSystem.Money(), tax);
        this.ShowWarning(s"Arasaka Tax: -\(tax) eddies");
        return true;
    }

    // ===== METRO STRIKE =====

    private func TryStartMetroStrike() -> Bool {
        let questHandler: ref<APQuestHandler> = GameInstance.GetScriptableSystemsContainer(this.GetGameInstance()).Get(n"Archipelago.APQuestHandler") as APQuestHandler;
        if !IsDefined(questHandler) || !questHandler.IsPassedPrologue() || !this.IsFastTravelEnabled() {
            return false;
        }
        this.SetRemaining("ap_trp_metroStrike", 300);
        this.LockFastTravel();
        this.ShowWarning("Metro Strike");
        return true;
    }

    private func UpdateMetroStrike() -> Void {
        let remaining: Int32 = this.GetRemaining("ap_trp_metroStrike");
        if remaining <= 0 {
            return;
        }
        remaining -= 1;
        this.SetRemaining("ap_trp_metroStrike", remaining);
        if remaining == 0 {
            this.UnlockFastTravel();
            return;
        }
        if this.IsFastTravelEnabled() {
            this.LockFastTravel();
        }
    }

    private func IsFastTravelEnabled() -> Bool {
        let fastTravel: ref<FastTravelSystem> = GameInstance.GetScriptableSystemsContainer(this.GetGameInstance()).Get(n"FastTravelSystem") as FastTravelSystem;
        return IsDefined(fastTravel) && fastTravel.IsFastTravelEnabled();
    }

    // Linked to a status effect that V does not have: the game then drops the lock when a save is
    // loaded, so it cannot stay forever if the mod is removed. UpdateMetroStrike puts it back.
    private func LockFastTravel() -> Void {
        FastTravelSystem.AddFastTravelLock(n"APMetroStrike", this.GetGameInstance(), t"GameplayRestriction.BlockFastTravel");
    }

    private func UnlockFastTravel() -> Void {
        FastTravelSystem.RemoveFastTravelLock(n"APMetroStrike", this.GetGameInstance());
    }
}

public class APDelayedTrapTick extends DelayCallback {
    public let trapSystem: wref<APDelayedTrapSystem>;

    public func Call() -> Void {
        if IsDefined(this.trapSystem) {
            this.trapSystem.OnTick();
        }
    }
}
