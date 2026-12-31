cmake_minimum_required(VERSION 3.10)
project(openrosde_flexbe_states)

find_package(ament_cmake REQUIRED)
find_package(ament_cmake_python REQUIRED)

# Install the states, which a behavior imports as 'openrosde_flexbe_states.<state>'.
ament_python_install_package(${PROJECT_NAME})

ament_package()
