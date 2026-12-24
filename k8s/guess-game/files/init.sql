-- A partida "healthcheck" (senha "ok") é usada pela liveness do backend.
-- Criar a tabela aqui evita uma corrida entre réplicas. Os IDs reais têm oito
-- caracteres, portanto não colidem com este identificador reservado.
CREATE TABLE IF NOT EXISTS game (
    game_id TEXT PRIMARY KEY,
    password TEXT,
    attempts INTEGER
);
INSERT INTO game (game_id, password, attempts)
VALUES ('healthcheck', 'b2s=', 0)
ON CONFLICT (game_id) DO NOTHING;
