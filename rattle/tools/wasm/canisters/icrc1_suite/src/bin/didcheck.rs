// Copyright 2026 Anthropic PBC
// SPDX-License-Identifier: Apache-2.0

//! `didcheck OURS [STANDARD]`: checks that OURS is a Candid service, and with STANDARD, that OURS's service (without
//! its install argument) is a subtype of STANDARD's, as `didc check` does (NOTES-deploy.md).

use candid::types::subtype::{subtype, Gamma};
use candid_parser::utils::CandidSource;
fn main() {
    let a: Vec<String> = std::env::args().collect();
    let (env, ours) = CandidSource::File(std::path::Path::new(&a[1])).load().expect("ours");
    let ours = ours.expect("a service");
    println!("ours: a valid service, {} type definitions", env.0.len());
    if a.len() > 2 {
        let (env2, theirs) = CandidSource::File(std::path::Path::new(&a[2])).load().expect("theirs");
        let mut env = env;
        let theirs = env.merge_type(env2, theirs.expect("a service"));
        let ours = env.trace_type(&ours).unwrap();
        let ours = if let candid::types::TypeInner::Class(_, t) = ours.as_ref() { t.clone() } else { ours };
        let theirs = env.trace_type(&theirs).unwrap();
        let theirs = if let candid::types::TypeInner::Class(_, t) = theirs.as_ref() { t.clone() } else { theirs };
        match subtype(&mut Gamma::new(), &env, &ours, &theirs) {
            Ok(()) => println!("ours <: theirs: yes"),
            Err(e) => println!("ours <: theirs: no: {e}"),
        }
    }
}
