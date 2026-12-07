// Copyright (c) Michael Grier.

use super::protocol::{Disposition, State};

#[test]
fn a_grant_is_claimed_by_one_waiter() {
    let mut state = State::<u64, u64, ()>::new();
    let first = state.join(10);
    let second = state.join(20);
    assert!(state.publish(7));
    assert_eq!(state.claim(first), Some(7));
    assert_eq!(state.claim(second), None);
    assert_eq!(state.disposition, Disposition::Claimed);
}

#[test]
fn expiring_every_waiter_leaves_the_grant_for_release() {
    let mut state = State::<u64, u64, ()>::new();
    let first = state.join(10);
    let second = state.join(20);
    state.publish(7);
    assert!(state.expire(first));
    assert!(state.expire(second));
    assert_eq!(state.release_unclaimed(), Some(7));
    assert_eq!(state.disposition, Disposition::Released);
}

#[cfg(canopy_loom)]
#[test]
fn loom_claim_and_expiry_are_exclusive() {
    loom::model(|| {
        let mut initial = State::<u64, u64, ()>::new();
        let waiter = initial.join(10);
        initial.publish(7);
        let state = loom::sync::Arc::new(loom::sync::Mutex::new(initial));

        let claiming = loom::sync::Arc::clone(&state);
        let claim = loom::thread::spawn(move || claiming.lock().unwrap().claim(waiter));
        let expiring = loom::sync::Arc::clone(&state);
        let expire = loom::thread::spawn(move || expiring.lock().unwrap().expire(waiter));

        let claimed = claim.join().unwrap();
        let expired = expire.join().unwrap();
        assert_ne!(claimed.is_some(), expired);
        if expired {
            assert!(state.lock().unwrap().claim(waiter).is_none());
            assert_eq!(state.lock().unwrap().release_unclaimed(), Some(7));
        }
    });
}

#[cfg(canopy_loom)]
#[test]
fn loom_only_one_waiter_claims_a_grant() {
    loom::model(|| {
        let mut initial = State::<u64, u64, ()>::new();
        let first = initial.join(10);
        let second = initial.join(20);
        initial.publish(7);
        let state = loom::sync::Arc::new(loom::sync::Mutex::new(initial));

        let first_state = loom::sync::Arc::clone(&state);
        let first_claim = loom::thread::spawn(move || first_state.lock().unwrap().claim(first));
        let second_state = loom::sync::Arc::clone(&state);
        let second_claim = loom::thread::spawn(move || second_state.lock().unwrap().claim(second));

        let claimed = [first_claim.join().unwrap(), second_claim.join().unwrap()];
        assert_eq!(claimed.iter().filter(|value| value.is_some()).count(), 1);
        assert!(state.lock().unwrap().grant.is_none());
        assert_eq!(state.lock().unwrap().disposition, Disposition::Claimed);
    });
}

#[cfg(canopy_loom)]
#[test]
fn loom_claim_and_release_are_exclusive() {
    loom::model(|| {
        let mut initial = State::<u64, u64, ()>::new();
        let waiter = initial.join(10);
        initial.publish(7);
        let state = loom::sync::Arc::new(loom::sync::Mutex::new(initial));

        let claiming = loom::sync::Arc::clone(&state);
        let claim = loom::thread::spawn(move || claiming.lock().unwrap().claim(waiter));
        let releasing = loom::sync::Arc::clone(&state);
        let release = loom::thread::spawn(move || releasing.lock().unwrap().release_unclaimed());

        assert_eq!(claim.join().unwrap(), Some(7));
        assert_eq!(release.join().unwrap(), None);
        assert_eq!(state.lock().unwrap().disposition, Disposition::Claimed);
    });
}

#[cfg(canopy_loom)]
#[test]
fn loom_unclaimed_grant_is_released_once() {
    loom::model(|| {
        let mut initial = State::<u64, u64, ()>::new();
        let first = initial.join(10);
        let second = initial.join(20);
        initial.publish(7);
        let state = loom::sync::Arc::new(loom::sync::Mutex::new(initial));

        let first_state = loom::sync::Arc::clone(&state);
        let first_expiry = loom::thread::spawn(move || first_state.lock().unwrap().expire(first));
        let second_state = loom::sync::Arc::clone(&state);
        assert!(first_expiry.join().unwrap());
        let second_expiry =
            loom::thread::spawn(move || second_state.lock().unwrap().expire(second));
        assert!(second_expiry.join().unwrap());
        assert_eq!(state.lock().unwrap().release_unclaimed(), Some(7));
        assert_eq!(state.lock().unwrap().release_unclaimed(), None);
        assert_eq!(state.lock().unwrap().disposition, Disposition::Released);
    });
}
