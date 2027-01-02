-- Compatibility names for addons written before XiusCore.Mover.
-- The registry, saved anchors, drag overlays and combat queue all live in Modules/Mover.
function XiusUI:RegisterMover(key, frame, label, onUnlockChanged, onReset, onSave)
    if type(label) == "function" then
        onSave, onReset, onUnlockChanged, label = onReset, onUnlockChanged, label, nil
    end
    return self.Mover:Register(key, frame, {
        label = label, legacy = true, onUnlockChanged = onUnlockChanged,
        onReset = onReset, onSave = onSave,
    })
end

function XiusUI:UnregisterMover(key)
    return self.Mover:Unregister(key)
end

function XiusUI:ApplyRegisteredMovers(unlocked)
    return self.Mover:SetUnlocked(unlocked, true)
end
