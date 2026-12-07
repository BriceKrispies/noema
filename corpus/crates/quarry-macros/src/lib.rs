//! `#[derive(SettingsKeys)]`: maps struct fields to settings key strings.
//!
//! Each field carries `#[settings(key = "...")]`. The derive adds an associated const per field
//! (the field name in upper case) and `ENTRIES`, the (field, key) pairs.

use proc_macro::TokenStream;
use quote::{format_ident, quote};
use syn::{parse_macro_input, Data, DeriveInput, Fields, LitStr};

#[proc_macro_derive(SettingsKeys, attributes(settings))]
pub fn derive_settings_keys(input: TokenStream) -> TokenStream {
    let input = parse_macro_input!(input as DeriveInput);
    match expand(&input) {
        Ok(tokens) => tokens.into(),
        Err(err) => err.to_compile_error().into(),
    }
}

fn expand(input: &DeriveInput) -> syn::Result<proc_macro2::TokenStream> {
    let Data::Struct(data) = &input.data else {
        return Err(syn::Error::new_spanned(
            &input.ident,
            "SettingsKeys needs a struct",
        ));
    };
    let Fields::Named(fields) = &data.fields else {
        return Err(syn::Error::new_spanned(
            &input.ident,
            "SettingsKeys needs named fields",
        ));
    };

    let mut consts = Vec::new();
    let mut entries = Vec::new();
    for field in &fields.named {
        let ident = field.ident.as_ref().expect("named field");
        let mut key: Option<LitStr> = None;
        for attr in field.attrs.iter().filter(|a| a.path().is_ident("settings")) {
            attr.parse_nested_meta(|meta| {
                if meta.path.is_ident("key") {
                    key = Some(meta.value()?.parse()?);
                    Ok(())
                } else {
                    Err(meta.error("expected `key = \"...\"`"))
                }
            })?;
        }
        let key = key
            .ok_or_else(|| syn::Error::new_spanned(ident, "missing #[settings(key = \"...\")]"))?;
        let const_name = format_ident!("{}", ident.to_string().to_uppercase());
        let field_name = ident.to_string();
        consts.push(quote! { pub const #const_name: &'static str = #key; });
        entries.push(quote! { (#field_name, #key) });
    }

    let name = &input.ident;
    Ok(quote! {
        impl #name {
            #(#consts)*
            /// (field name, settings key) for every field, in declaration order.
            pub const ENTRIES: &'static [(&'static str, &'static str)] = &[#(#entries),*];
        }
    })
}
