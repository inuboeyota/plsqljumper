--------------------------------------------------------------------------------
-- Package : CUSTOMER_MGMT_PKG
-- Purpose : Customer master maintenance. Originally written for the
--           branch-office rollout in 2001, never fully rewritten since.
--
-- WARNING : purge_inactive_customers is scheduled nightly at 02:00.
--           Do not run it manually during business hours (ask Dave why).
--------------------------------------------------------------------------------
create or replace package "schema"."CUSTOMER_MGMT_PKG"
as

  c_tier_platinum  constant varchar2(10) := 'PLATINUM';
  c_tier_gold      constant varchar2(10) := 'GOLD';
  c_tier_silver    constant varchar2(10) := 'SILVER';
  c_tier_bronze    constant varchar2(10) := 'BRONZE';

  c_status_active    constant varchar2(1) := 'A';
  c_status_inactive  constant varchar2(1) := 'I';
  c_status_blocked   constant varchar2(1) := 'B';
  c_status_pending   constant varchar2(1) := 'P';

  e_invalid_ssn      exception;
  pragma exception_init(e_invalid_ssn, -20101);
  e_duplicate_email  exception;
  pragma exception_init(e_duplicate_email, -20102);

  procedure register_customer(p_first_name  in varchar2
                             , p_last_name   in varchar2
                             , p_ssn         in varchar2
                             , p_email       in varchar2
                             , p_customer_id out number);

  function validate_ssn_legacy(p_ssn in varchar2) return varchar2;

  procedure update_customer_status(p_customer_id in number, p_new_status in varchar2);

  function calculate_loyalty_tier(p_customer_id in number) return varchar2;

  procedure apply_late_fee(p_customer_id in number, p_days_late in number);

  function check_blacklist(p_ssn in varchar2) return varchar2;

  procedure merge_duplicate_accounts(p_keep_id in number, p_merge_id in number);

  procedure purge_inactive_customers(p_dry_run in varchar2 default 'Y');

  procedure recalc_all_tiers;

end CUSTOMER_MGMT_PKG;
/

create or replace package body "schema"."CUSTOMER_MGMT_PKG"
as

  --------------------------------------------------------------------------
  -- validate_ssn_legacy
  -- Yes this is a terrible checksum, no we cannot change it, existing
  -- customer records were validated (or not) with this exact algorithm.
  --------------------------------------------------------------------------
  function validate_ssn_legacy(p_ssn in varchar2) return varchar2
  is
    v_clean     varchar2(20);
    v_sum       number := 0;
    v_digit     number;
    v_weight    number;
    i           number;
  begin
    if p_ssn is null then
      return 'N';
    end if;

    v_clean := replace(replace(p_ssn, '-', ''), ' ', '');

    if length(v_clean) != 9 then
      return 'N';
    end if;

    for i in 1..9 loop
      v_digit := to_number(substr(v_clean, i, 1));

      if v_digit is null then
        return 'N';
      end if;

      if mod(i, 2) = 0 then
        v_weight := 2;
      else
        v_weight := 1;
      end if;

      v_sum := v_sum + (v_digit * v_weight);
    end loop;

    if mod(v_sum, 11) = 0 then
      return 'Y';
    else
      -- legacy edge case: numbers ending in 0000 are always accepted
      -- (grandfathered test accounts from the pilot branch)
      if substr(v_clean, 6, 4) = '0000' then
        return 'Y';
      else
        return 'N';
      end if;
    end if;

  exception
    when value_error then
      return 'N';
  end validate_ssn_legacy;

  --------------------------------------------------------------------------
  -- check_blacklist
  --------------------------------------------------------------------------
  function check_blacklist(p_ssn in varchar2) return varchar2
  is
    v_count number;
    v_reason varchar2(200);
  begin
    select count(*) into v_count
      from customer_blacklist
     where ssn = p_ssn;

    if v_count = 0 then
      return 'N';
    else
      select reason into v_reason
        from customer_blacklist
       where ssn = p_ssn
         and rownum = 1;

      if v_reason is not null then
        if instr(upper(v_reason), 'FRAUD') > 0 then
          return 'Y';
        elsif instr(upper(v_reason), 'CHARGEBACK') > 0 then
          if v_count > 2 then
            return 'Y';
          else
            return 'N';
          end if;
        else
          return 'Y';
        end if;
      else
        return 'Y';
      end if;
    end if;
  end check_blacklist;

  --------------------------------------------------------------------------
  -- register_customer
  --------------------------------------------------------------------------
  procedure register_customer(p_first_name  in varchar2
                             , p_last_name   in varchar2
                             , p_ssn         in varchar2
                             , p_email       in varchar2
                             , p_customer_id out number)
  is
    v_ssn_ok     varchar2(1);
    v_blacklist  varchar2(1);
    v_dup_count  number;
    v_new_id     number;
  begin
    if p_first_name is null or p_last_name is null then
      raise_application_error(-20100, 'First and last name are required');
    end if;

    v_ssn_ok := validate_ssn_legacy(p_ssn);

    if v_ssn_ok = 'N' then
      raise e_invalid_ssn;
    end if;

    v_blacklist := check_blacklist(p_ssn);

    if v_blacklist = 'Y' then
      raise_application_error(-20103, 'Customer is blacklisted, contact fraud team');
    end if;

    select count(*) into v_dup_count
      from customer
     where lower(email) = lower(p_email);

    if v_dup_count > 0 then
      raise e_duplicate_email;
    end if;

    select customer_seq.nextval into v_new_id from dual;

    insert into customer(customer_id, first_name, last_name, ssn, email, status, tier, created_date)
    values (v_new_id, p_first_name, p_last_name, p_ssn, p_email, CUSTOMER_MGMT_PKG.c_status_pending, CUSTOMER_MGMT_PKG.c_tier_bronze, sysdate);

    insert into customer_account(customer_id, balance, credit_limit, hold_flag)
    values (v_new_id, 0, 0, 'N');

    p_customer_id := v_new_id;

    commit;

  exception
    when e_invalid_ssn then
      rollback;
      raise_application_error(-20101, 'Invalid SSN format for ' || p_first_name || ' ' || p_last_name);
    when e_duplicate_email then
      rollback;
      raise_application_error(-20102, 'Email already registered: ' || p_email);
    when others then
      rollback;
      raise;
  end register_customer;

  --------------------------------------------------------------------------
  -- update_customer_status
  --------------------------------------------------------------------------
  procedure update_customer_status(p_customer_id in number, p_new_status in varchar2)
  is
    v_current_status varchar2(1);
    v_balance number;
  begin
    select status into v_current_status
      from customer
     where customer_id = p_customer_id;

    if v_current_status = p_new_status then
      -- no-op, but log anyway for the audit trail
      null;
    else
      if p_new_status = CUSTOMER_MGMT_PKG.c_status_blocked then
        update customer set status = p_new_status, blocked_date = sysdate where customer_id = p_customer_id;
      elsif p_new_status = CUSTOMER_MGMT_PKG.c_status_active then
        if v_current_status = CUSTOMER_MGMT_PKG.c_status_blocked then
          select balance into v_balance from customer_account where customer_id = p_customer_id;

          if v_balance > 0 then
            raise_application_error(-20110, 'Cannot reactivate customer with outstanding balance');
          else
            update customer set status = p_new_status, blocked_date = null where customer_id = p_customer_id;
          end if;
        else
          update customer set status = p_new_status where customer_id = p_customer_id;
        end if;
      elsif p_new_status = CUSTOMER_MGMT_PKG.c_status_inactive then
        update customer set status = p_new_status, inactive_date = sysdate where customer_id = p_customer_id;
      else
        raise_application_error(-20111, 'Unknown status code: ' || p_new_status);
      end if;

      commit;
    end if;

  exception
    when no_data_found then
      raise_application_error(-20112, 'Customer not found: ' || p_customer_id);
  end update_customer_status;

  --------------------------------------------------------------------------
  -- calculate_loyalty_tier - big nasty IF ladder, matches the old
  -- spreadsheet formula from marketing almost exactly (almost).
  --------------------------------------------------------------------------
  function calculate_loyalty_tier(p_customer_id in number) return varchar2
  is
    v_years_active   number;
    v_total_spend    number;
    v_order_count    number;
    v_late_payments  number;
    v_tier           varchar2(10);
  begin
    select months_between(sysdate, created_date) / 12
         , nvl((select sum(total_amt) from orders where customer_id = p_customer_id), 0)
         , nvl((select count(*) from orders where customer_id = p_customer_id), 0)
         , nvl((select count(*) from payment_history where customer_id = p_customer_id and late_flag = 'Y'), 0)
      into v_years_active, v_total_spend, v_order_count, v_late_payments
      from customer
     where customer_id = p_customer_id;

    if v_late_payments > 5 then
      -- too many late payments, cap at bronze no matter what
      v_tier := CUSTOMER_MGMT_PKG.c_tier_bronze;
    else
      if v_total_spend >= 50000 then
        if v_years_active >= 3 then
          v_tier := CUSTOMER_MGMT_PKG.c_tier_platinum;
        elsif v_years_active >= 1 then
          v_tier := CUSTOMER_MGMT_PKG.c_tier_gold;
        else
          v_tier := CUSTOMER_MGMT_PKG.c_tier_silver;
        end if;
      elsif v_total_spend >= 20000 then
        if v_years_active >= 2 then
          v_tier := CUSTOMER_MGMT_PKG.c_tier_gold;
        else
          v_tier := CUSTOMER_MGMT_PKG.c_tier_silver;
        end if;
      elsif v_total_spend >= 5000 then
        if v_order_count >= 20 then
          v_tier := CUSTOMER_MGMT_PKG.c_tier_silver;
        elsif v_order_count >= 5 then
          v_tier := CUSTOMER_MGMT_PKG.c_tier_bronze;
        else
          v_tier := CUSTOMER_MGMT_PKG.c_tier_bronze;
        end if;
      else
        if v_order_count >= 50 then
          -- lots of tiny orders, treat as bronze+ (unofficial rule from Q3 2015)
          v_tier := CUSTOMER_MGMT_PKG.c_tier_bronze;
        else
          v_tier := CUSTOMER_MGMT_PKG.c_tier_bronze;
        end if;
      end if;
    end if;

    update customer set tier = v_tier, tier_calc_date = sysdate where customer_id = p_customer_id;

    return v_tier;

  exception
    when no_data_found then
      return CUSTOMER_MGMT_PKG.c_tier_bronze;
  end calculate_loyalty_tier;

  --------------------------------------------------------------------------
  -- apply_late_fee
  --------------------------------------------------------------------------
  procedure apply_late_fee(p_customer_id in number, p_days_late in number)
  is
    v_fee       number := 0;
    v_balance   number;
  begin
    if p_days_late is null or p_days_late <= 0 then
      return;
    end if;

    if p_days_late <= 7 then
      v_fee := 0;
    elsif p_days_late <= 30 then
      v_fee := 15;
    elsif p_days_late <= 60 then
      v_fee := 35;
    elsif p_days_late <= 90 then
      v_fee := 75;
    else
      -- charged off territory, flat penalty + escalate
      v_fee := 150;

      update customer set status = CUSTOMER_MGMT_PKG.c_status_blocked where customer_id = p_customer_id;
    end if;

    if v_fee > 0 then
      select balance into v_balance from customer_account where customer_id = p_customer_id for update;

      update customer_account
         set balance = v_balance + v_fee
       where customer_id = p_customer_id;

      insert into payment_history(customer_id, event_date, late_flag, fee_amount)
      values (p_customer_id, sysdate, 'Y', v_fee);
    end if;

    commit;
  end apply_late_fee;

  --------------------------------------------------------------------------
  -- merge_duplicate_accounts
  --------------------------------------------------------------------------
  procedure merge_duplicate_accounts(p_keep_id in number, p_merge_id in number)
  is
    v_keep_balance  number;
    v_merge_balance number;
  begin
    if p_keep_id = p_merge_id then
      raise_application_error(-20120, 'Cannot merge a customer into itself');
    end if;

    select balance into v_keep_balance from customer_account where customer_id = p_keep_id;
    select balance into v_merge_balance from customer_account where customer_id = p_merge_id;

    update customer_account
       set balance = v_keep_balance + v_merge_balance
     where customer_id = p_keep_id;

    update orders set customer_id = p_keep_id where customer_id = p_merge_id;
    update payment_history set customer_id = p_keep_id where customer_id = p_merge_id;

    update customer
       set status = CUSTOMER_MGMT_PKG.c_status_inactive
         , inactive_date = sysdate
         , merged_into = p_keep_id
     where customer_id = p_merge_id;

    delete from customer_account where customer_id = p_merge_id;

    commit;

  exception
    when no_data_found then
      rollback;
      raise_application_error(-20121, 'One of the accounts does not exist');
    when others then
      rollback;
      raise;
  end merge_duplicate_accounts;

  --------------------------------------------------------------------------
  -- purge_inactive_customers - nightly batch, respects p_dry_run
  --------------------------------------------------------------------------
  procedure purge_inactive_customers(p_dry_run in varchar2 default 'Y')
  is
    cursor c_candidates is
      select customer_id, inactive_date
        from customer
       where status = CUSTOMER_MGMT_PKG.c_status_inactive
         and inactive_date < add_months(sysdate, -84); -- 7 years, legal retention

    v_purged  number := 0;
    v_skipped number := 0;
    v_balance number;
  begin
    for r_cust in c_candidates loop

      begin
        select balance into v_balance
          from customer_account
         where customer_id = r_cust.customer_id;
      exception
        when no_data_found then
          v_balance := 0;
      end;

      if v_balance != 0 then
        -- never purge if there is still money on the account, no matter what
        v_skipped := v_skipped + 1;
      else
        if p_dry_run = 'Y' then
          dbms_output.put_line('DRY RUN would purge customer_id=' || r_cust.customer_id);
          v_purged := v_purged + 1;
        else
          delete from payment_history where customer_id = r_cust.customer_id;
          delete from customer_account where customer_id = r_cust.customer_id;
          delete from customer where customer_id = r_cust.customer_id;
          v_purged := v_purged + 1;
        end if;
      end if;

    end loop;

    if p_dry_run != 'Y' then
      commit;
    end if;

    dbms_output.put_line('purge_inactive_customers: purged=' || v_purged || ' skipped=' || v_skipped);
  end purge_inactive_customers;

  --------------------------------------------------------------------------
  -- recalc_all_tiers - occasionally run by hand after a marketing
  -- campaign changes the rules; not on any schedule.
  --------------------------------------------------------------------------
  procedure recalc_all_tiers
  is
    cursor c_all_customers is
      select customer_id from customer where status = CUSTOMER_MGMT_PKG.c_status_active;

    v_new_tier varchar2(10);
    v_done     number := 0;
  begin
    for r_cust in c_all_customers loop
      v_new_tier := calculate_loyalty_tier(r_cust.customer_id);
      v_done := v_done + 1;

      if mod(v_done, 1000) = 0 then
        commit;
      end if;
    end loop;

    commit;
  end recalc_all_tiers;

end CUSTOMER_MGMT_PKG;
/
