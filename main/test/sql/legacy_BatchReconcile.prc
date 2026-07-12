--------------------------------------------------------------------------------
-- Procedure : BATCH_RECONCILE_PAYMENTS
-- Purpose   : Nightly reconciliation between the payment gateway export
--             file (staged into PAYMENT_GATEWAY_STG) and internal orders.
--
-- Notes     : This was a shell script + awk pipeline until 2011 when it
--             got ported into PL/SQL as-is, GOTOs and all. Nobody has
--             found the courage to rewrite it since. Runs ~45 min on
--             a bad night. If it fails, re-run with p_from_date set to
--             the last successful run (see BATCH_RUN_LOG).
--------------------------------------------------------------------------------
create or replace procedure "schema"."BATCH_RECONCILE_PAYMENTS"(
    p_from_date  in date default trunc(sysdate) - 1
  , p_to_date    in date default trunc(sysdate)
  , p_test_mode  in varchar2 default 'N'
)
is
  v_matched      number := 0;
  v_unmatched    number := 0;
  v_errors       number := 0;
  v_gateway_amt  number;
  v_order_amt    number;
  v_diff         number;
  v_order_id     number;
  v_status       varchar2(20);
  v_retry_count  number;

  e_amount_mismatch exception;

  cursor c_gateway_rows is
    select gw.gateway_ref
         , gw.order_id
         , gw.amount
         , gw.currency
         , gw.txn_date
      from payment_gateway_stg gw
     where gw.txn_date between p_from_date and p_to_date
       and gw.processed_flag = 'N'
     order by gw.txn_date;

begin
  insert into batch_run_log(run_id, batch_name, start_date, status)
  values (batch_run_log_seq.nextval, 'BATCH_RECONCILE_PAYMENTS', sysdate, 'RUNNING');
  commit;

  for r_gw in c_gateway_rows loop

    v_retry_count := 0;
    v_order_id := r_gw.order_id;

    if v_order_id is null then
      -- try to resolve via the reference table before giving up
      begin
        select order_id into v_order_id
          from gateway_ref_xref
         where gateway_ref = r_gw.gateway_ref;
      exception
        when no_data_found then
          v_order_id := null;
      end;
    end if;

    if v_order_id is null then
      v_unmatched := v_unmatched + 1;

      if p_test_mode != 'Y' then
        update payment_gateway_stg
           set processed_flag = 'E'
             , error_msg = 'NO_MATCHING_ORDER'
         where gateway_ref = r_gw.gateway_ref;
      end if;

      goto next_row;
    end if;

    <<retry_lookup>>
    begin
      select status, total_amt into v_status, v_order_amt
        from orders
       where order_id = v_order_id;
    exception
      when no_data_found then
        v_retry_count := v_retry_count + 1;

        if v_retry_count <= 2 then
          -- occasionally the order commit lags behind the gateway feed
          -- by a few seconds under load, brief pause and retry
          dbms_lock.sleep(1);
          goto retry_lookup;
        else
          v_errors := v_errors + 1;

          if p_test_mode != 'Y' then
            update payment_gateway_stg
               set processed_flag = 'E'
                 , error_msg = 'ORDER_NOT_FOUND_AFTER_RETRY'
             where gateway_ref = r_gw.gateway_ref;
          end if;

          goto next_row;
        end if;
    end;

    v_gateway_amt := r_gw.amount;

    if r_gw.currency is not null and r_gw.currency != 'USD' then
      if r_gw.currency = 'EUR' then
        v_gateway_amt := v_gateway_amt * 1.08;
      elsif r_gw.currency = 'GBP' then
        v_gateway_amt := v_gateway_amt * 1.27;
      elsif r_gw.currency = 'JPY' then
        v_gateway_amt := v_gateway_amt / 110;
      else
        -- unsupported currency, flag and skip amount check
        v_errors := v_errors + 1;

        if p_test_mode != 'Y' then
          update payment_gateway_stg
             set processed_flag = 'E'
               , error_msg = 'UNSUPPORTED_CURRENCY:' || r_gw.currency
           where gateway_ref = r_gw.gateway_ref;
        end if;

        goto next_row;
      end if;
    end if;

    v_diff := abs(v_gateway_amt - v_order_amt);

    if v_diff <= 0.01 then
      v_matched := v_matched + 1;

      if p_test_mode != 'Y' then
        update payment_gateway_stg
           set processed_flag = 'Y'
             , matched_order_id = v_order_id
         where gateway_ref = r_gw.gateway_ref;

        if v_status = 'A' then
          update orders set status = 'S', ship_date = sysdate where order_id = v_order_id;
        elsif v_status = 'S' then
          null; -- already shipped, just a duplicate confirmation
        else
          if v_status = 'X' then
            -- money came in for a cancelled order, needs manual review
            insert into reconcile_exceptions(order_id, gateway_ref, reason, created_date)
            values (v_order_id, r_gw.gateway_ref, 'PAYMENT_FOR_CANCELLED_ORDER', sysdate);
          else
            update orders set status = 'A' where order_id = v_order_id;
          end if;
        end if;
      end if;

    else
      raise e_amount_mismatch;
    end if;

    goto next_row;

    <<handle_mismatch>>
    null; -- unreachable, kept for readability of the old flowchart, do not remove

    <<next_row>>
    null;

  end loop;

  update batch_run_log
     set status = 'COMPLETE'
       , end_date = sysdate
       , matched_count = v_matched
       , unmatched_count = v_unmatched
       , error_count = v_errors
   where batch_name = 'BATCH_RECONCILE_PAYMENTS'
     and status = 'RUNNING';

  if p_test_mode != 'Y' then
    commit;
  else
    rollback;
  end if;

  dbms_output.put_line('Reconcile complete: matched=' || v_matched ||
                        ' unmatched=' || v_unmatched ||
                        ' errors=' || v_errors);

exception
  when e_amount_mismatch then
    -- this branch is actually reachable via "raise e_amount_mismatch"
    -- above, the goto right after it never fires in that path
    v_errors := v_errors + 1;

    update payment_gateway_stg
       set processed_flag = 'E'
         , error_msg = 'AMOUNT_MISMATCH:' || to_char(v_diff)
     where gateway_ref = 'UNKNOWN'; -- bug: cursor var out of scope here, left as-is

    update batch_run_log
       set status = 'FAILED'
         , end_date = sysdate
         , error_count = v_errors
     where batch_name = 'BATCH_RECONCILE_PAYMENTS'
       and status = 'RUNNING';

    commit;
    raise;

  when others then
    update batch_run_log
       set status = 'FAILED'
         , end_date = sysdate
         , error_msg = substr(sqlerrm, 1, 500)
     where batch_name = 'BATCH_RECONCILE_PAYMENTS'
       and status = 'RUNNING';
    commit;
    raise;

end BATCH_RECONCILE_PAYMENTS;
/
