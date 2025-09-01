--===========================================================
-- XP Rate Control System
-- Autor: Ariel Camilo
--===========================================================

-- CONFIGURACIÓN GLOBAL
local ABSOLUTE_MAX = 60          -- Límite duro: jamás podrá superarse
local ABSOLUTE_MIN = 1           -- Límite inferior absoluto
local MIN, MAX = ABSOLUTE_MIN, 5 -- Inicialización provisional

--===========================================================
-- TABLAS EN BASE DE DATOS
--===========================================================

-- Tabla de límites globales
local limitCreationSQL = [[
CREATE TABLE IF NOT EXISTS xp_rate_limits (
    id TINYINT UNSIGNED PRIMARY KEY DEFAULT 1,
    limit_min MEDIUMINT UNSIGNED NOT NULL DEFAULT 1,
    limit_max MEDIUMINT UNSIGNED NOT NULL DEFAULT 5
)]]

-- Crear tabla y asegurar un registro único
AuthDBQuery(limitCreationSQL)
AuthDBExecute("INSERT IGNORE INTO xp_rate_limits (id, limit_min, limit_max) VALUES (1,1,5)")

-- Tabla de configuración por jugador
AuthDBExecute([[
CREATE TABLE IF NOT EXISTS xp_rate (
    player INT UNSIGNED PRIMARY KEY,
    rate MEDIUMINT UNSIGNED,
    is_active TINYINT UNSIGNED DEFAULT 1
)]])

--===========================================================
-- HELPERS
--===========================================================

-- Leer límites actuales desde DB
local function get_limits()
    local q = AuthDBQuery("SELECT limit_min, limit_max FROM xp_rate_limits WHERE id = 1 LIMIT 1")
    if not q then return ABSOLUTE_MIN, 5 end

    local minv = q:GetUInt32(0)
    local maxv = q:GetUInt32(1)

    -- Enforce límites absolutos
    if minv < ABSOLUTE_MIN then minv = ABSOLUTE_MIN end
    if maxv > ABSOLUTE_MAX then maxv = ABSOLUTE_MAX end

    return minv, maxv
end

-- Inicializar MIN y MAX en runtime
MIN, MAX = get_limits()

-- Normalizar jugadores fuera de rango
AuthDBExecute(string.format("UPDATE xp_rate SET rate = %d WHERE rate < %d", MIN, MIN))
AuthDBExecute(string.format("UPDATE xp_rate SET rate = %d WHERE rate > %d", MAX, MAX))

--===========================================================
-- EVENTOS
--===========================================================

-- Al iniciar sesión
local function ON_PLAYER_LOGIN(e, P)
    local guid = P:GetGUIDLow()
    local xp, isActive = MIN, 1
    local Q = AuthDBQuery("SELECT rate, is_active FROM xp_rate WHERE player = " .. guid)

    if Q then
        xp = Q:GetUInt32(0)
        isActive = Q:GetUInt32(1)
    else
        AuthDBExecute(string.format(
            "INSERT IGNORE INTO xp_rate (player, rate, is_active) VALUES (%d, %d, 1)", guid, MIN
        ))
    end

    -- Clampear a los límites actuales
    MIN, MAX = get_limits()
    if xp < MIN then xp = MIN end
    if xp > MAX then xp = MAX end

    local estado = (isActive == 1) and "Activada" or "Desactivada"
    P:SendBroadcastMessage(string.format(
        "|CFFFF9900Tu ganancia de XP es de: %dx (%s)|r", xp, estado
    ))
end

-- Cuando se otorga XP
local function ON_PLAYER_GIVE_XP(e, P, AMOUNT, NPC, SOURCE)
    local guid = P:GetGUIDLow()
    local Q = AuthDBQuery("SELECT rate, is_active FROM xp_rate WHERE player = " .. guid)
    if not Q then return AMOUNT end

    local xp = Q:GetUInt32(0)
    local isActive = Q:GetUInt32(1)

    MIN, MAX = get_limits()
    if xp < MIN then xp = MIN end
    if xp > MAX then xp = MAX end

    if isActive == 1 then
        return xp * AMOUNT
    else
        return 0
    end
end

-- Comandos de chat
local function ON_PLAYER_CHAT(event, player, msg, Type, lang)
    local text = string.lower(msg)
    local guid = player:GetGUIDLow()

    -- xp set <número>
    do
        local valueStr = text:match("^xp%s+set%s+([%-]?%d+)$")
        if valueStr then
            local n = tonumber(valueStr)
            if not n then
                player:SendBroadcastMessage("|CFFFF0000Error: Ingresa un número entero.|r")
                return false
            end
            n = math.floor(n)

            local limMin, limMax = get_limits()
            if n < limMin then n = limMin end
            if n > limMax then n = limMax end

            AuthDBExecute(string.format("UPDATE xp_rate SET rate = %d WHERE player = %d", n, guid))
            player:SendBroadcastMessage(string.format(
                "|CFFFF9900Tu nueva ganancia de XP es: %dx|r", n
            ))
            return false
        end
    end

    -- xp off / xp on
    if text == "xp off" then
        AuthDBExecute(string.format("UPDATE xp_rate SET is_active = 0 WHERE player = %d", guid))
        player:SendBroadcastMessage("|CFFFF9900Has desactivado la ganancia de XP.|r")
        return false
    end

    if text == "xp on" then
        AuthDBExecute(string.format("UPDATE xp_rate SET is_active = 1 WHERE player = %d", guid))
        player:SendBroadcastMessage("|CFFFF9900Has activado la ganancia de XP.|r")
        return false
    end

    -- limit min <número>
    do
        local valStr = text:match("^limit%s+min%s+([%-]?%d+)$")
        if valStr then
            if not player:IsGM() then
                player:SendBroadcastMessage('|CFFFF0000Error: No tienes permisos para cambiar los límites.|r')
                return false
            end

            local newMin = tonumber(valStr)
            if not newMin then
                player:SendBroadcastMessage('|CFFFF0000Error: Ingresa un número entero para el límite mínimo.|r')
                return false
            end
            newMin = math.floor(newMin)

            local curMin, curMax = get_limits()
            if not curMax then
                player:SendBroadcastMessage('|CFFFF0000Error: No se pudieron leer los límites actuales en la DB.|r')
                return false
            end

            if newMin > curMax then
                player:SendBroadcastMessage(
                '|CFFFF0000Error: El límite mínimo no puede ser mayor que el límite máximo actual (' .. curMax .. ').|r')
                return false
            end

            AuthDBExecute(string.format("UPDATE xp_rate_limits SET limit_min = %d", newMin))
            AuthDBExecute(string.format("UPDATE xp_rate SET rate = %d WHERE rate < %d", newMin, newMin)) -- rectificación
            player:SendBroadcastMessage('|CFFFF9900Límite mínimo actualizado a ' .. newMin .. '.|r')
            return false
        end
    end

    -- limit max <número>
    do
        local valStr = text:match("^limit%s+max%s+([%-]?%d+)$")
        if valStr then
            if not player:IsGM() then
                player:SendBroadcastMessage('|CFFFF0000Error: No tienes permisos para cambiar los límites.|r')
                return false
            end

            local newMax = tonumber(valStr)
            if not newMax then
                player:SendBroadcastMessage('|CFFFF0000Error: Ingresa un número entero para el límite máximo.|r')
                return false
            end
            newMax = math.floor(newMax)

            -- no permitir mayor que 60
            if newMax > 60 then newMax = 60 end

            local curMin, curMax = get_limits()
            if not curMin then
                player:SendBroadcastMessage('|CFFFF0000Error: No se pudieron leer los límites actuales en la DB.|r')
                return false
            end

            if newMax < curMin then
                player:SendBroadcastMessage(
                '|CFFFF0000Error: El límite máximo no puede ser menor que el límite mínimo actual (' .. curMin .. ').|r')
                return false
            end

            AuthDBExecute(string.format("UPDATE xp_rate_limits SET limit_max = %d", newMax))
            AuthDBExecute(string.format("UPDATE xp_rate SET rate = %d WHERE rate > %d", newMax, newMax)) -- rectificación
            player:SendBroadcastMessage('|CFFFF9900Límite máximo actualizado a ' .. newMax .. '.|r')
            return false
        end
    end
end

--===========================================================
-- REGISTRO DE EVENTOS
--===========================================================
RegisterPlayerEvent(12, ON_PLAYER_GIVE_XP)
RegisterPlayerEvent(3, ON_PLAYER_LOGIN)
RegisterPlayerEvent(18, ON_PLAYER_CHAT)
