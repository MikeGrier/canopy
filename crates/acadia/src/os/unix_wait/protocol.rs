// Copyright (c) Michael Grier.

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) struct Waiter<D> {
    pub id: u64,
    pub deadline: D,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum Disposition {
    None,
    Pending,
    Claimed,
    Released,
}

#[derive(Debug)]
pub(super) struct State<G, D, E> {
    pub waiters: Vec<Waiter<D>>,
    pub grant: Option<G>,
    pub disposition: Disposition,
    pub failure: Option<E>,
    pub worker_running: bool,
    pub generation: u64,
    next_waiter: u64,
}

impl<G, D: Copy + Ord, E> State<G, D, E> {
    pub fn new() -> Self {
        Self {
            waiters: Vec::new(),
            grant: None,
            disposition: Disposition::None,
            failure: None,
            worker_running: false,
            generation: 0,
            next_waiter: 0,
        }
    }

    pub fn join(&mut self, deadline: D) -> u64 {
        self.next_waiter += 1;
        let id = self.next_waiter;
        let waiter = Waiter { id, deadline };
        let position = self
            .waiters
            .partition_point(|present| present.deadline <= deadline);
        self.waiters.insert(position, waiter);
        id
    }

    pub fn contains(&self, id: u64) -> bool {
        self.waiters.iter().any(|waiter| waiter.id == id)
    }

    pub fn expire(&mut self, id: u64) -> bool {
        if self.waiters.first().is_none_or(|waiter| waiter.id != id) {
            return false;
        }
        self.waiters.remove(0);
        true
    }

    pub fn publish(&mut self, grant: G) -> bool {
        if self.grant.replace(grant).is_some() {
            panic!("a waiter queue cannot publish a second grant");
        }
        self.disposition = Disposition::Pending;
        !self.waiters.is_empty()
    }

    pub fn claim(&mut self, id: u64) -> Option<G> {
        self.grant.as_ref()?;
        let position = self.waiters.iter().position(|waiter| waiter.id == id)?;
        self.waiters.remove(position);
        let grant = self.grant.take();
        if grant.is_some() {
            self.disposition = Disposition::Claimed;
        }
        grant
    }

    pub fn release_unclaimed(&mut self) -> Option<G> {
        if !self.waiters.is_empty() {
            return None;
        }
        let grant = self.grant.take();
        if grant.is_some() {
            self.disposition = Disposition::Released;
        }
        grant
    }
}
