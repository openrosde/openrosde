cmake_minimum_required(VERSION 3.10)
project(openrosde_user_flexbe_behaviors)

find_package(ament_cmake REQUIRED)
find_package(ament_cmake_python REQUIRED)

# Install the behaviors, and their manifests and settings into 'lib/', where FlexBE looks for them on ROS 2.
ament_python_install_package(${PROJECT_NAME})
install(DIRECTORY config manifest
  DESTINATION lib/${PROJECT_NAME}
)

ament_package()
