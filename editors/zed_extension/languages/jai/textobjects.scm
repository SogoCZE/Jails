; Procedures
(declaration
  value: (value_list
    (procedure
      body: (block
        "{"
        (_)* @function.inside
        "}")))) @function.around

(declaration
  value: (value_list
    (inline_expression
      (procedure
        body: (block
          "{"
          (_)* @function.inside
          "}"))))) @function.around

(lambda_expression) @function.around

; Structs, unions and enums
(declaration
  value: (value_list
    (struct_type
      body: (struct_body
        "{"
        (_)* @class.inside
        "}")))) @class.around

(declaration
  value: (value_list
    (enum_type
      body: (enum_body
        "{"
        (_)* @class.inside
        "}")))) @class.around

; Comments
(comment)+ @comment.around
(block_comment) @comment.around
