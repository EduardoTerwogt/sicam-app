create extension if not exists pg_cron;

-- Cada tarea programada deja un renglón en esta bitácora y nada lo borra solo.
-- 09:00 UTC son las 3 de la mañana en México.
select cron.schedule(
  'limpiar-bitacora-de-tareas',
  '0 9 * * *',
  $$delete from cron.job_run_details where end_time < now() - interval '30 days'$$
);
