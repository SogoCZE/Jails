(declaration
  name: [(identifier) (operator_name)] @name
  "::" @context
  value: (value_list
    (procedure
      parameters: (parameter_list) @context @_parameters
      result: (return_list)? @context))
  (#not-match? @_parameters "\n")) @item

(declaration
  name: [(identifier) (operator_name)] @name
  "::" @context
  value: (value_list
    (procedure
      parameters: (parameter_list
        "(" @context
        ")" @context) @_parameters
      result: (return_list)? @context))
  (#match? @_parameters "\n")) @item

(declaration
  name: (identifier) @name
  "::" @context
  value: (value_list
    (struct_type
      kind: _ @context
      parameters: (parameter_list)? @context))) @item

(declaration
  name: (identifier) @name
  "::" @context
  value: (value_list
    (enum_type
      kind: _ @context
      backing_type: (_)? @context))) @item

(declaration
  name: (identifier) @name
  "::" @context
  value: (value_list (type_directive) @context)) @item

(declaration
  name: (identifier) @name
  "::" @context
  value: (value_list
    (lambda_expression
      parameters: (parameter_list) @context))) @item

(declaration
  name: (identifier) @name
  "::"
  value: (value_list . (_ !parameters !kind) @_value)
  (#not-match? @_value "^#type")
  (#not-match? @item "^[^:]*,")) @item

((declaration
  name: (identifier) @name @item
  "::") @_declaration
  (#match? @_declaration "^[^:]*,"))

(source_file
  (declaration
    name: (identifier) @name @item
    [":" ":="]))

(source_file
  (_
    (declaration
      name: (identifier) @name @item
      [":" ":="])))

(scope_directive
  ["#scope_file" "#scope_module" "#scope_export"] @name) @item

(struct_body
  (declaration
    name: (identifier) @name @item
    [":" ":="]))

(enum_body
  (expression_statement (identifier) @name) @item)
