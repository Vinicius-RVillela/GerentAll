-- =====================================================================
-- GerentAll: registro de acesso sem o texto de logins que não existem
-- LGPD (minimização, art. 6º, III; segurança, art. 46): quando a pessoa
-- digita a SENHA no campo de login, o texto ia puro para log_acesso.
-- A API nova grava "(login não cadastrado)" no lugar; isto limpa o que
-- já estava gravado. O IP e a hora continuam.
--
-- Pode rodar de novo sem estragar nada. Como root:
--   mysql -u root -p gerentall < database/mariadb/atualizacoes/2026-12-04_log_acesso_sem_login_inexistente.sql
-- =====================================================================

USE gerentall;

UPDATE log_acesso
   SET email_informado = '(login não cadastrado)'
 WHERE usuario_id IS NULL
   AND email_informado <> '(login não cadastrado)';
